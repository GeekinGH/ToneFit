import AirliftFFI
import Foundation

/// Opt-in persistence for the runtime log. The in-memory buffer is always kept
/// so a failure still has evidence to export; only the on-disk mirror is gated.
private enum LogPersistenceCache {
    static let key = "ToneZeroDiskLoggingEnabled"

    static var enabled: Bool {
        get { UserDefaults.standard.bool(forKey: key) }
        set { UserDefaults.standard.set(newValue, forKey: key) }
    }
}

/// Thread-safe runtime log collector.
///
/// The Rust/FFI layer calls the C log callback from arbitrary threads, so
/// writes are guarded by a lock and the UI drains the buffer on demand.
final class ToneZeroLog {
    static let shared = ToneZeroLog()

    private let lock = NSLock()
    private var lines: [String] = []
    private let capacity = 1000

    /// Off by default: normal use leaves no trace on disk. The setting is
    /// persisted so a user who turns it on keeps that behaviour across launches.
    private var diskLogging = LogPersistenceCache.enabled

    var diskLoggingEnabled: Bool {
        get {
            lock.lock()
            defer { lock.unlock() }
            return diskLogging
        }
        set {
            lock.lock()
            let changed = diskLogging != newValue
            diskLogging = newValue
            LogPersistenceCache.enabled = newValue
            let buffer = lines
            lock.unlock()

            if changed {
                if newValue {
                    writeToDisk(buffer)
                } else {
                    lock.lock()
                    try? fileHandle?.close()
                    fileHandle = nil
                    try? FileManager.default.removeItem(at: logFileURL)
                    lock.unlock()
                }
            }
            append("log: disk persistence \(newValue ? "enabled" : "disabled")")
        }
    }

    /// The Rust/FFI log callback also lives here.
    private let logFileURL: URL
    private var fileHandle: FileHandle?
    private let maxFileBytes = 512 * 1024
    /// Writing a log line is cheap, but stat-ing the file is not; checking the
    /// size every 200 lines is enough to keep a long session bounded.
    private var writesSinceSizeCheck = 0
    private let sizeCheckInterval = 200

    private init() {
        let fm = FileManager.default
        let base = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        if !fm.fileExists(atPath: base.path) {
            try? fm.createDirectory(at: base, withIntermediateDirectories: true)
        }
        logFileURL = base.appendingPathComponent("ToneZero-log.txt")
        redactHistoricalPINs()
        if diskLogging { openLogFile() }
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

    /// Append a line from any thread. Memory is unconditional; disk is opt-in.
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
        guard diskLogging else { return }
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

    /// Called after a failed operation: the in-memory buffer is written to disk
    /// even when routine disk logging is off, so the evidence survives a kill
    /// or an export. Does NOT change the user's setting.
    func flushToDisk() {
        lock.lock()
        let buffer = lines
        lock.unlock()
        guard !buffer.isEmpty else { return }
        writeToDisk(buffer)
        append("log: memory buffer flushed to disk after a failure")
    }

    /// Replaces the on-disk mirror with the given lines. Taking the lock avoids
    /// interleaving with concurrent FFI callbacks; swapping the whole file
    /// avoids duplicates when this runs more than once in a session.
    private func writeToDisk(_ buffer: [String]) {
        guard !buffer.isEmpty else { return }
        lock.lock()
        defer { lock.unlock() }
        try? fileHandle?.close()
        fileHandle = nil
        let fm = FileManager.default
        try? fm.removeItem(at: logFileURL)
        fm.createFile(atPath: logFileURL.path, contents: nil)
        fileHandle = try? FileHandle(forWritingTo: logFileURL)
        fileHandle?.seekToEndOfFile()
        guard let data = (buffer.joined(separator: "\n") + "\n").data(using: .utf8) else { return }
        try? fileHandle?.write(contentsOf: data)
        writesSinceSizeCheck = 0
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
    /// mirror so a run cut short by the system is still readable; when disk
    /// logging is off (or a flush has not happened) it falls back to memory.
    func exportText() -> String {
        let stamp = ISO8601DateFormatter().string(from: Date())
        lock.lock()
        let disk = (try? String(contentsOf: logFileURL, encoding: .utf8)) ?? ""
        let memory = lines.joined(separator: "\n")
        lock.unlock()
        // When disk logging is off the file may be an old build's leftover,
        // or the one-off failure flush — in both cases memory is current.
        let body = diskLogging && !disk.isEmpty ? disk : memory
        return "ToneZero log — \(stamp)\n----------------------------\n\(body)"
    }

    func clear() {
        lock.lock()
        defer { lock.unlock() }
        lines.removeAll()
        try? fileHandle?.close()
        fileHandle = nil
        try? FileManager.default.removeItem(at: logFileURL)
        if diskLogging { openLogFile() }
    }
}

/// Non-capturing C callback so it can be passed to the Airlift FFI as a
/// function pointer. Rust calls it with a NUL-terminated message string.
private let alLogBridge: @convention(c) (UnsafeMutableRawPointer?, UnsafePointer<CChar>?) -> Void = { _, msg in
    guard let msg = msg else { return }
    ToneZeroLog.shared.append(String(cString: msg))
}

extension ToneZeroLog {
    /// The C callback to hand to `al_exploit_read_file` / `al_exploit_write_dir`.
    /// `@convention(c)` function types are Sendable, so it can be nonisolated and
    /// passed from AirliftToneTransport's nonisolated static helpers.
    nonisolated static var ffiCallback: @convention(c) (UnsafeMutableRawPointer?, UnsafePointer<CChar>?) -> Void {
        alLogBridge
    }
}

/// Bridges the Rust `tracing` output into the log.
///
/// The pairing host lives in Rust: whether a connection was accepted, from which
/// peer, and where the handshake failed are only reported there. Without this
/// the log stops at "advertising" and cannot say whether the device ever dialled.
enum ToneZeroRustLog {
    private static var installed = false

    static func install() {
        guard !installed else { return }
        installed = true
        let rc = al_log_init(alLogBridge, nil)
        ToneZeroLog.shared.append("rust log bridge installed rc=\(rc) (0=ok, 1=already)")
    }
}
