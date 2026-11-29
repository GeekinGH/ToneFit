import AirliftFFI
import Foundation

/// Thread-safe runtime log collector.
///
/// The Rust/FFI layer calls the C log callback from arbitrary threads, so
/// writes are guarded by a lock and the UI drains the buffer on demand.
final class ToneFitLog {
    static let shared = ToneFitLog()

    private let lock = NSLock()
    private var lines: [String] = []
    private let capacity = 1000

    /// Pairing failures happen while the app is backgrounded or killed, so the
    /// buffer is mirrored to disk. Without this the evidence disappears at the
    /// exact moment we need it.
    private let logFileURL: URL
    private var fileHandle: FileHandle?
    private let maxFileBytes = 512 * 1024
    /// Writing a log line is cheap, but stating the file isn't; checking the
    /// size every 200 lines is enough to keep a long session bounded.
    private var writesSinceSizeCheck = 0
    private let sizeCheckInterval = 200

    private init() {
        let fm = FileManager.default
        let base = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        if !fm.fileExists(atPath: base.path) {
            try? fm.createDirectory(at: base, withIntermediateDirectories: true)
        }
        logFileURL = base.appendingPathComponent("ToneFit-log.txt")
        redactHistoricalPINs()
        openLogFile()
    }

    /// Old builds wrote the pairing PIN into the on-disk log. Scrub those
    /// lines once at launch so an exported log can never carry a live code.
    private func redactHistoricalPINs() {
        guard let data = FileManager.default.contents(atPath: logFileURL.path),
              var text = String(data: data, encoding: .utf8) else { return }
        let original = text
        text = text.replacingOccurrences(
            of: #"pairing: PIN GENERATED [0-9]+"#,
            with: "pairing: PIN GENERATED [redacted]",
            options: .regularExpression
        )
        text = text.replacingOccurrences(
            of: #"pairing: PIN callback fired on background thread: [0-9]+"#,
            with: "pairing: PIN callback fired on background thread [redacted]",
            options: .regularExpression
        )
        guard text != original else { return }
        try? text.write(to: logFileURL, atomically: true, encoding: .utf8)
    }

    /// Append a line from any thread.
    func append(_ line: String) {
        lock.lock()
        defer { lock.unlock() }
        lines.append(line)
        if lines.count > capacity {
            lines.removeFirst(lines.count - capacity)
        }
        persistLocked(line)
    }

    private func openLogFile() {
        let fm = FileManager.default
        let attrs = try? fm.attributesOfItem(atPath: logFileURL.path)
        let size = (attrs?[.size] as? Int) ?? 0
        if size > maxFileBytes {
            try? fm.removeItem(at: logFileURL)
        }
        if !fm.fileExists(atPath: logFileURL.path) {
            fm.createFile(atPath: logFileURL.path, contents: nil)
        }
        fileHandle = try? FileHandle(forWritingTo: logFileURL)
        fileHandle?.seekToEndOfFile()
    }

    private func persistLocked(_ line: String) {
        if fileHandle == nil { openLogFile() }
        guard let data = (line + "\n").data(using: .utf8) else { return }
        try? fileHandle?.write(contentsOf: data)
        writesSinceSizeCheck += 1
        if writesSinceSizeCheck >= sizeCheckInterval {
            writesSinceSizeCheck = 0
            rollIfOversized()
        }
    }

    /// `openLogFile` only trims at launch, so one long session — a verbose
    /// pairing run, for instance — could grow past the cap until the next cold
    /// start. This closes that gap; the file is replaced rather than truncated
    /// so a reader never sees a half-written tail.
    private func rollIfOversized() {
        let attrs = try? FileManager.default.attributesOfItem(atPath: logFileURL.path)
        let size = (attrs?[.size] as? Int) ?? 0
        guard size > maxFileBytes else { return }
        try? fileHandle?.close()
        fileHandle = nil
        try? FileManager.default.removeItem(at: logFileURL)
        openLogFile()
    }

    /// Return all collected lines so far and clear the buffer.
    func drain() -> [String] {
        lock.lock()
        defer { lock.unlock() }
        let out = lines
        lines.removeAll()
        return out
    }

    /// Return all collected lines without clearing.
    func snapshot() -> [String] {
        lock.lock()
        defer { lock.unlock() }
        return lines
    }

    /// Timestamped log text for exporting / sharing. Prefers the on-disk
    /// mirror so a run cut short by the system is still readable.
    func exportText() -> String {
        let stamp = ISO8601DateFormatter().string(from: Date())
        lock.lock()
        let disk = (try? String(contentsOf: logFileURL, encoding: .utf8)) ?? ""
        let memory = lines.joined(separator: "\n")
        lock.unlock()
        let body = disk.isEmpty ? memory : disk
        return "ToneFit log — \(stamp)\n----------------------------\n\(body)"
    }

    func clear() {
        lock.lock()
        defer { lock.unlock() }
        lines.removeAll()
        try? fileHandle?.close()
        fileHandle = nil
        try? FileManager.default.removeItem(at: logFileURL)
        openLogFile()
    }
}

/// Non-capturing C callback so it can be passed to the Airlift FFI as a
/// function pointer. Rust calls it with a NUL-terminated message string.
private let alLogBridge: @convention(c) (UnsafeMutableRawPointer?, UnsafePointer<CChar>?) -> Void = { _, msg in
    guard let msg = msg else { return }
    ToneFitLog.shared.append(String(cString: msg))
}

extension ToneFitLog {
    /// The C callback to hand to `al_exploit_read_file` / `al_exploit_write_dir`.
    /// `@convention(c)` function types are Sendable, so it can be nonisolated and
    /// passed from AirliftToneTransport's nonisolated static helpers.
    nonisolated static var ffiCallback: @convention(c) (UnsafeMutableRawPointer?, UnsafePointer<CChar>?) -> Void {
        alLogBridge
    }
}

/// Bridges the Rust `tracing` output into the on-disk log.
///
/// The pairing host lives in Rust: whether a connection was accepted, from which
/// peer, and where the handshake failed are only reported there. Without this
/// the log stops at "advertising" and cannot say whether the device ever dialled.
enum ToneFitRustLog {
    private static var installed = false

    static func install() {
        guard !installed else { return }
        installed = true
        let rc = al_log_init(alLogBridge, nil)
        ToneFitLog.shared.append("rust log bridge installed rc=\(rc) (0=ok, 1=already)")
    }
}
