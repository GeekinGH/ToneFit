import AVFoundation
import AirliftFFI
import Darwin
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
    private var sawResult = false

    private let probeType = "_aircardprobe._tcp"

    /// Returns true when the probe could both publish and browse its own
    /// throwaway service — i.e. Local Network permission is effectively granted.
    @discardableResult
    func request(timeout: TimeInterval = 3) async -> Bool {
        sawResult = false
        await withCheckedContinuation { (cont: CheckedContinuation<Void, Never>) in
            continuation = cont

            let params = NWParameters.tcp
            params.includePeerToPeer = true

            let listener = try? NWListener(using: params)
            listener?.service = NWListener.Service(name: "ProbeCheck", type: probeType)
            listener?.newConnectionHandler = { $0.cancel() }
            listener?.stateUpdateHandler = { state in
                if case let .failed(error) = state {
                    ProbeLog.shared.append("local-network: listener FAILED \(error)")
                }
            }
            self.listener = listener

            let browser = NWBrowser(for: .bonjour(type: probeType, domain: nil), using: params)
            browser.browseResultsChangedHandler = { [weak self] results, _ in
                guard !results.isEmpty else { return }
                Task { @MainActor in
                    self?.sawResult = true
                    self?.finish()
                }
            }
            browser.stateUpdateHandler = { state in
                if case let .failed(error) = state {
                    ProbeLog.shared.append("local-network: browser FAILED \(error)")
                }
            }
            self.browser = browser

            listener?.start(queue: .main)
            browser.start(queue: .main)

            DispatchQueue.main.asyncAfter(deadline: .now() + timeout) { [weak self] in
                MainActor.assumeIsolated { self?.finish() }
            }
        }
        ProbeLog.shared.append("local-network: permission \(sawResult ? "OK (self-service discovered)" : "UNCONFIRMED (nothing found in \(Int(timeout))s)")")
        return sawResult
    }

    private func finish() {
        guard let continuation else { return }
        self.continuation = nil
        continuation.resume()
        browser?.cancel(); browser = nil
        listener?.cancel(); listener = nil
    }
}

// MARK: - Address rendering

/// Turns the raw sockaddr blobs NetService hands back into something readable,
/// so the log shows which address the pairing client would have to dial.
enum ProbeAddress {
    static func strings(from data: [Data]) -> [String] {
        data.map { blob in
            blob.withUnsafeBytes { raw -> String in
                guard let base = raw.baseAddress else { return "?" }
                var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
                let length = socklen_t(raw.count)
                let status = getnameinfo(
                    base.assumingMemoryBound(to: sockaddr.self), length,
                    &host, socklen_t(host.count), nil, 0, NI_NUMERICHOST
                )
                guard status == 0 else { return "?" }
                let portBlob: UInt16 = raw.count >= MemoryLayout<sockaddr_in>.size
                    ? base.assumingMemoryBound(to: sockaddr_in.self).pointee.sin_port
                    : 0
                let port = UInt16(bigEndian: portBlob)
                return port == 0 ? String(cString: host) : "\(String(cString: host)):\(port)"
            }
        }
    }
}

// MARK: - Rust log bridge

/// The pairing host is Rust. Its `tracing` output is the only place that says
/// whether a TCP connection ever arrived (`device connected from …`) or where
/// the handshake died — none of that is visible from Swift. `al_log_init`
/// installs the forwarding subscriber and can only be called once per process.
/// Non-capturing C callback: Rust calls it from arbitrary threads.
private let probeRustLogBridge: @convention(c) (UnsafeMutableRawPointer?, UnsafePointer<CChar>?) -> Void = { _, message in
    guard let message else { return }
    ProbeLog.shared.append("rust: " + String(cString: message))
}

enum ProbeRustLog {
    private static var installed = false

    static func install() {
        guard !installed else { return }
        installed = true
        let rc = al_log_init(probeRustLogBridge, nil)
        ProbeLog.shared.append("al_log_init rc=\(rc) (0=installed, 1=already)")
    }
}

// MARK: - Interface dump

/// Lists the addresses the pairing client could dial. If the only non-loopback
/// address is a link-local IPv6 one, or there is nothing but `en0=169.254.x`,
/// the SRV target has nowhere sensible to resolve to and the client's connect
/// attempt dies before it ever reaches our listener.
enum ProbeInterfaces {
    static func summary() -> String {
        var head: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&head) == 0, let first = head else { return "getifaddrs failed" }
        defer { freeifaddrs(head) }

        var parts: [String] = []
        var index = first
        while true {
            let entry = index.pointee
            let flags = Int32(entry.ifa_flags)
            if flags & IFF_UP != 0, flags & IFF_LOOPBACK == 0, let address = entry.ifa_addr {
                let family = address.pointee.sa_family
                if family == UInt8(AF_INET) || family == UInt8(AF_INET6) {
                    var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
                    let status = getnameinfo(
                        address, socklen_t(address.pointee.sa_len),
                        &host, socklen_t(host.count), nil, 0, NI_NUMERICHOST
                    )
                    if status == 0 {
                        let name = String(cString: entry.ifa_name)
                        parts.append("\(name)=\(String(cString: host))")
                    }
                }
            }
            guard let next = entry.ifa_next else { break }
            index = next
        }
        return parts.isEmpty ? "no active non-loopback interface" : parts.joined(separator: " ")
    }
}

// MARK: - Dual-stack preflight

/// Answers one question before the pairing host binds: on this OS, does a
/// socket bound to `::` also answer IPv4 clients?
///
/// The device's own pairing client resolves the advertised `.local` name to an
/// AAAA record first. With an IPv4-only bind every one of those attempts is
/// refused, which looks exactly like "the PIN never appears". This preflight
/// uses a throwaway socket so it can never disturb the pairing listener.
enum ProbeDualStack {
    static func summary() -> String {
        let fd = socket(AF_INET6, SOCK_STREAM, 0)
        guard fd >= 0 else { return "dual-stack preflight: socket() failed errno=\(errno)" }
        defer { close(fd) }

        var one: Int32 = 1
        setsockopt(fd, SOL_SOCKET, SO_REUSEADDR, &one, socklen_t(MemoryLayout<Int32>.size))

        var addr = sockaddr_in6()
        addr.sin6_len = UInt8(MemoryLayout<sockaddr_in6>.size)
        addr.sin6_family = sa_family_t(AF_INET6)
        addr.sin6_port = 0
        addr.sin6_addr = in6addr_any

        let bound = withUnsafePointer(to: &addr) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { sa in
                Darwin.bind(fd, sa, socklen_t(MemoryLayout<sockaddr_in6>.size))
            }
        }
        guard bound == 0 else { return "dual-stack preflight: bind :: failed errno=\(errno)" }
        guard Darwin.listen(fd, 4) == 0 else {
            return "dual-stack preflight: listen failed errno=\(errno)"
        }

        var name = sockaddr_in6()
        var length = socklen_t(MemoryLayout<sockaddr_in6>.size)
        _ = withUnsafeMutablePointer(to: &name) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { sa in
                getsockname(fd, sa, &length)
            }
        }
        let port = UInt16(bigEndian: name.sin6_port)
        let v4 = canConnect(port: port, ipv6: false)
        let v6 = canConnect(port: port, ipv6: true)
        return "dual-stack preflight: bind :: ok port=\(port) acceptsIPv4=\(v4 ? "yes" : "no") acceptsIPv6=\(v6 ? "yes" : "no")"
    }

    private static func canConnect(port: UInt16, ipv6: Bool) -> Bool {
        let fd = socket(ipv6 ? AF_INET6 : AF_INET, SOCK_STREAM, 0)
        guard fd >= 0 else { return false }
        defer { close(fd) }

        if ipv6 {
            var addr = sockaddr_in6()
            addr.sin6_len = UInt8(MemoryLayout<sockaddr_in6>.size)
            addr.sin6_family = sa_family_t(AF_INET6)
            addr.sin6_port = port.bigEndian
            addr.sin6_addr = in6addr_loopback
            return withUnsafePointer(to: &addr) { pointer in
                pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { sa in
                    Darwin.connect(fd, sa, socklen_t(MemoryLayout<sockaddr_in6>.size)) == 0
                }
            }
        }

        var addr = sockaddr_in()
        addr.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        addr.sin_family = sa_family_t(AF_INET)
        addr.sin_port = port.bigEndian
        addr.sin_addr.s_addr = inet_addr("127.0.0.1")
        return withUnsafePointer(to: &addr) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { sa in
                Darwin.connect(fd, sa, socklen_t(MemoryLayout<sockaddr_in>.size)) == 0
            }
        }
    }
}

// MARK: - Self test

/// Answers one question the pairing flow cannot: can this process receive an
/// inbound TCP connection that was discovered over Bonjour? Uses a throwaway
/// service type so it never touches the pairing listener or its single accept.
final class ProbeSelfTest {
    private let lock = NSLock()
    private let semaphore = DispatchSemaphore(value: 0)
    private var settled = false
    private var verdict = "no attempt"
    private var listener: NWListener?
    private var browser: NWBrowser?
    private var connection: NWConnection?
    private var started = Date()

    private let serviceType = "_tonefitprobe._tcp"

    /// Blocking; call from a background queue.
    func run(timeout: TimeInterval = 8) -> String {
        started = Date()
        let params = NWParameters.tcp
        params.includePeerToPeer = true

        guard let listener = try? NWListener(using: params, on: .any) else {
            return "self-test: could not create listener"
        }
        listener.service = NWListener.Service(name: "ToneFitProbeSelfTest", type: serviceType)
        listener.stateUpdateHandler = { [weak self] state in
            guard let self else { return }
            switch state {
            case .ready:
                let port = listener.port?.rawValue ?? 0
                self.startBrowser()
                ProbeLog.shared.append("self-test: listener ready port=\(port)")
            case let .failed(error):
                self.settle("self-test: listener failed \(error)")
            default:
                break
            }
        }
        listener.newConnectionHandler = { connection in
            ProbeLog.shared.append("self-test: inbound connection accepted")
            connection.start(queue: .global())
            connection.receive(minimumIncompleteLength: 1, maximumLength: 64) { _, _, _, _ in
                connection.send(content: Data("pong".utf8), completion: .contentProcessed { _ in
                    connection.cancel()
                })
            }
        }
        self.listener = listener
        listener.start(queue: .global())

        if semaphore.wait(timeout: .now() + timeout) == .timedOut {
            settle("self-test: TIMEOUT — Bonjour service never resolved back to a working connection")
        } else {
            ProbeLog.shared.append("self-test: finished in \(Int(Date().timeIntervalSince(started) * 1000))ms")
        }

        browser?.cancel(); browser = nil
        connection?.cancel(); connection = nil
        listener.cancel()
        self.listener = nil
        return verdict
    }

    private func startBrowser() {
        let params = NWParameters.tcp
        params.includePeerToPeer = true
        let browser = NWBrowser(for: .bonjour(type: serviceType, domain: nil), using: params)
        browser.browseResultsChangedHandler = { [weak self] results, _ in
            guard let self, self.connection == nil, let first = results.first else { return }
            ProbeLog.shared.append("self-test: browse found the service, dialing")
            self.dial(first.endpoint)
        }
        browser.stateUpdateHandler = { [weak self] state in
            if case let .failed(error) = state {
                self?.settle("self-test: browser failed \(error)")
            }
        }
        browser.start(queue: .global())
        self.browser = browser
    }

    private func dial(_ endpoint: NWEndpoint) {
        let connection = NWConnection(to: endpoint, using: .tcp)
        connection.stateUpdateHandler = { [weak self] state in
            guard let self else { return }
            switch state {
            case .ready:
                connection.send(content: Data("ping".utf8), completion: .contentProcessed { _ in })
                connection.receive(minimumIncompleteLength: 1, maximumLength: 16) { data, _, _, _ in
                    let reply = data.map { String(decoding: $0, as: UTF8.self) } ?? ""
                    self.settle(reply == "pong"
                        ? "self-test: OK — Bonjour discovery + inbound TCP both work"
                        : "self-test: connection ready but reply was \"\(reply)\"")
                    connection.cancel()
                }
            case let .failed(error):
                self.settle("self-test: dial failed \(error)")
            default:
                break
            }
        }
        connection.start(queue: .global())
        self.connection = connection
    }

    private func settle(_ line: String) {
        lock.lock()
        if settled {
            lock.unlock()
            return
        }
        settled = true
        verdict = line
        lock.unlock()
        ProbeLog.shared.append(line)
        semaphore.signal()
    }
}

// MARK: - Signing

/// What the running binary was signed with.
///
/// On-device pairing sits under Developer Mode, and the target app is normally
/// a debuggable development build. If the profile in this bundle says
/// `get-task-allow` is false, or there is no profile at all, that difference is
/// worth knowing before blaming the pairing host again.
enum ProbeSigning {
    static func summary() -> String {
        let bundle = Bundle.main
        var parts = ["bundle=\(bundle.bundleIdentifier ?? "?")"]

        guard let path = bundle.path(forResource: "embedded", ofType: "mobileprovision"),
              let data = FileManager.default.contents(atPath: path) else {
            parts.append("profile=none")
            return parts.joined(separator: " ")
        }
        parts.append("profile=\(data.count)B")

        // The profile is a CMS blob; the plist inside is plain enough to scan.
        let text = String(decoding: data, as: UTF8.self)
        parts.append("get-task-allow=\(boolValue(in: text, key: "get-task-allow"))")
        for key in ["application-identifier", "com.apple.developer.team-identifier"] {
            if let value = stringValue(in: text, key: key) {
                parts.append("\(key)=\(value)")
            }
        }
        return parts.joined(separator: " ")
    }

    private static func boolValue(in text: String, key: String) -> String {
        guard let range = text.range(of: "<key>\(key)</key>") else { return "absent" }
        let tail = text[range.upperBound...].prefix(80)
        if tail.contains("<true/>") { return "true" }
        if tail.contains("<false/>") { return "false" }
        return "?"
    }

    private static func stringValue(in text: String, key: String) -> String? {
        guard let range = text.range(of: "<key>\(key)</key>") else { return nil }
        let tail = text[range.upperBound...].prefix(160)
        guard let start = tail.range(of: "<string>"),
              let end = tail.range(of: "</string>") else { return nil }
        return String(tail[start.upperBound..<end.lowerBound])
    }
}
