import AVFoundation
import Foundation
import Network

/// Append-only diagnostic log for the probe app.
///
/// The interesting events fire while the app is in the background (the user is
/// in Settings approving the PIN), so every line goes to disk immediately and
/// survives the app being suspended or killed.
final class ProbeLog {
    static let shared = ProbeLog()

    private let lock = NSLock()
    private var lines: [String] = []
    private let capacity = 600
    private let fileURL: URL
    private let formatter: DateFormatter

    private init() {
        let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        fileURL = documents.appendingPathComponent("probe-log.txt")
        formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "HH:mm:ss.SSS"
        // ShareLink needs an existing file even before the first line is logged.
        if !FileManager.default.fileExists(atPath: fileURL.path) {
            _ = FileManager.default.createFile(atPath: fileURL.path, contents: nil)
        }
    }

    var logFileURL: URL { fileURL }

    func append(_ text: String) {
        let stamp = formatter.string(from: Date())
        let line = "[\(stamp)] \(text)"
        lock.lock()
        lines.append(line)
        if lines.count > capacity {
            lines.removeFirst(lines.count - capacity)
        }
        let data = Data((line + "\n").utf8)
        if let handle = try? FileHandle(forWritingTo: fileURL) {
            defer { try? handle.close() }
            _ = try? handle.seekToEnd()
            try? handle.write(contentsOf: data)
        } else {
            try? data.write(to: fileURL, options: .atomic)
        }
        lock.unlock()
        NSLog("PairingProbe: %@", text)
    }

    func snapshot() -> [String] {
        lock.lock()
        defer { lock.unlock() }
        return lines
    }

    func text() -> String {
        snapshot().joined(separator: "\n")
    }

    func clear() {
        lock.lock()
        lines.removeAll()
        try? FileManager.default.removeItem(at: fileURL)
        lock.unlock()
    }
}

// MARK: - Keep alive

/// Holds a silent audio session so iOS keeps the app running while the user is
/// in Settings entering the PIN. Same behaviour as ToneFit's keep-alive.
@MainActor
final class ProbeAudioKeeper {
    private let engine = AVAudioEngine()
    private let player = AVAudioPlayerNode()
    private var running = false

    func start() {
        guard !running else { return }
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playback, mode: .default, options: [.mixWithOthers])
            try session.setActive(true)
            engine.attach(player)
            let format = engine.outputNode.inputFormat(forBus: 0)
            guard format.sampleRate > 0, format.channelCount > 0 else { return }
            engine.connect(player, to: engine.mainMixerNode, format: format)
            let frames = max(1024, AVAudioFrameCount(format.sampleRate))
            guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames) else { return }
            buffer.frameLength = frames
            if let data = buffer.floatChannelData {
                for channel in 0..<Int(format.channelCount) {
                    memset(data[channel], 0, Int(frames) * MemoryLayout<Float>.size)
                }
            }
            if !engine.isRunning { try engine.start() }
            player.scheduleBuffer(buffer, at: nil, options: .loops)
            player.play()
            running = true
        } catch {
            running = false
        }
    }

    func stop() {
        guard running else { return }
        running = false
        player.stop()
        if engine.isRunning { engine.stop() }
        try? AVAudioSession.sharedInstance().setActive(false, options: [.notifyOthersOnDeactivation])
    }
}

// MARK: - Local network permission

/// Same probe as ToneFit: briefly advertise and browse a throwaway service to
/// make iOS raise (or confirm) the Local Network prompt.
@MainActor
final class ProbeLocalNetwork {
    private var browser: NWBrowser?
    private var listener: NWListener?
    private var continuation: CheckedContinuation<Void, Never>?

    private let probeType = "_aircardprobe._tcp"

    func request(timeout: TimeInterval = 1.5) async {
        await withCheckedContinuation { (cont: CheckedContinuation<Void, Never>) in
            continuation = cont

            let params = NWParameters.tcp
            params.includePeerToPeer = true

            let listener = try? NWListener(using: params)
            listener?.service = NWListener.Service(name: "ProbeCheck", type: probeType)
            listener?.newConnectionHandler = { $0.cancel() }
            self.listener = listener

            let browser = NWBrowser(for: .bonjour(type: probeType, domain: nil), using: params)
            browser.browseResultsChangedHandler = { [weak self] results, _ in
                guard !results.isEmpty else { return }
                Task { @MainActor in self?.finish() }
            }
            self.browser = browser

            listener?.start(queue: .main)
            browser.start(queue: .main)

            DispatchQueue.main.asyncAfter(deadline: .now() + timeout) { [weak self] in
                MainActor.assumeIsolated { self?.finish() }
            }
        }
    }

    private func finish() {
        guard let continuation else { return }
        self.continuation = nil
        continuation.resume()
        browser?.cancel(); browser = nil
        listener?.cancel(); listener = nil
    }
}
