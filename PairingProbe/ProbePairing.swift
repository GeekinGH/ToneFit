import AudioToolbox
import AVFoundation
import AirliftFFI
import Combine
import Foundation
import Network
import UIKit
import UserNotifications

/// Drives the same RPPairing host ToneFit uses, stripped of everything else.
///
/// The point is a clean control experiment for "no PIN ever appears inside
/// LocalContainer": this app has no VPN, no file access, no tone logic — only
/// Bonjour advertising and the pairing host. If it reaches the PIN stage, the
/// problem is in ToneFit; if it does not, the problem is the container or the
/// system, and the on-screen timeline shows exactly which step stalls.
@MainActor
final class ProbePairing: ObservableObject {

    static let shared = ProbePairing()

    enum Phase: String {
        case idle = "Idle"
        case starting = "Starting host…"
        case broadcasting = "Advertising — open Settings"
        case pinShown = "PIN received"
        case paired = "Paired"
        case failed = "Failed"
    }

    @Published private(set) var phase: Phase = .idle
    @Published private(set) var running = false
    @Published private(set) var pin: String?
    @Published private(set) var serviceID: String?
    @Published private(set) var servicePort: Int32 = 0
    @Published private(set) var bonjourPublished = false
    @Published private(set) var bonjourError: String?
    @Published private(set) var lastOutcome: String?
    @Published private(set) var lines: [String] = []
    @Published private(set) var identityState: String = "unknown"

    /// The advertised identity is derived from this string: the pairing
    /// `identifier` is a UUIDv3 of the host name, so a fixed name means the
    /// device sees the same "host" on every run. This build appends a random
    /// suffix each start, so the device is offered a host it has never seen.
    private static let baseHostName = "ToneFitProbe"
    private let hostModel = "Mac17,7"
    /// `::` is dual-stack on Darwin: one socket answers IPv6 and IPv4. The
    /// advertised `.local` name resolves to AAAA records first, and the old
    /// IPv4-only bind refused every one of them, so the client gave up before
    /// the handshake ever started.
    private let bindAddress = "::"
    /// A fixed port, so a stale browse result on the device cannot point at a
    /// port this run no longer listens on.
    private static let fixedPort: UInt16 = 52063
    private var activeHostName = ""

    private static func freshHostName() -> String {
        "\(baseHostName)-\(Int.random(in: 1000...9999))"
    }

    private var netService: NetService?
    private let audio = ProbeAudioKeeper()
    private let localNetwork = ProbeLocalNetwork()
    private let speech = AVSpeechSynthesizer()

    nonisolated private static let altIRKKey = "probePairingAltIRK"
    nonisolated private static var storedAltIRK: String {
        get { UserDefaults.standard.string(forKey: altIRKKey) ?? "" }
        set { UserDefaults.standard.set(newValue, forKey: altIRKKey) }
    }

    private var pinDeadline: Task<Void, Never>?
    private var heartbeat: Task<Void, Never>?
    private var appStateObservers: [NSObjectProtocol] = []
    private let netDelegate = ProbeNetServiceDelegate()
    private let notificationDelegate = ProbeNotificationDelegate()

    private init() {
        identityState = Self.storedAltIRK.isEmpty ? "new" : "reused"
        lines = ProbeLog.shared.snapshot()

        netDelegate.onPublish = { [weak self] name, port in
            Task { @MainActor in
                guard let self else { return }
                self.bonjourPublished = true
                self.bonjourError = nil
                self.log("bonjour PUBLISHED name=\(name) port=\(port)")
                // Now, and only now, does resolving say where the client goes.
                self.netService?.resolve(withTimeout: 5)
            }
        }
        netDelegate.onFailure = { [weak self] description in
            Task { @MainActor in
                guard let self else { return }
                self.bonjourPublished = false
                self.bonjourError = description
                self.log("bonjour PUBLISH FAILED \(description)")
            }
        }
        netDelegate.onStop = { [weak self] name in
            Task { @MainActor in self?.log("bonjour stopped name=\(name)") }
        }
        netDelegate.onResolve = { [weak self] host, addresses in
            Task { @MainActor in
                self?.log("bonjour resolved host=\(host) addrs=\(addresses.isEmpty ? "none" : addresses.joined(separator: ","))")
            }
        }
        netDelegate.onResolveFailed = { [weak self] description in
            Task { @MainActor in self?.log("bonjour RESOLVE FAILED \(description)") }
        }

        let center = UNUserNotificationCenter.current()
        center.delegate = notificationDelegate
        center.requestAuthorization(options: [.alert, .sound]) { _, _ in }
    }

    var pairingFilePath: String {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("probe_pairing.plist").path
    }

    var pairingFileSize: Int {
        let attrs = try? FileManager.default.attributesOfItem(atPath: pairingFilePath)
        return attrs?[.size] as? Int ?? 0
    }

    // MARK: - Control

    func start() {
        guard !running else { return }
        running = true
        pin = nil
        serviceID = nil
        servicePort = 0
        bonjourPublished = false
        bonjourError = nil
        lastOutcome = nil
        phase = .starting

        UIApplication.shared.isIdleTimerDisabled = true
        ProbeRustLog.install()
        // The identifier is reused from the pairing file when one exists, and a
        // stored altIRK would make the host look already-paired, so a fresh
        // name only means anything if both go away.
        Self.storedAltIRK = ""
        identityState = "new"
        try? FileManager.default.removeItem(atPath: pairingFilePath)
        activeHostName = Self.freshHostName()
        log("start requested; fresh host name=\(activeHostName) identity=new port=\(Self.fixedPort)")
        log("signing: \(ProbeSigning.summary())")
        log("interfaces: \(ProbeInterfaces.summary())")
        log(ProbeDualStack.summary())
        startHeartbeat()
        installAppStateObservers()

        Task {
            await localNetwork.request()
            log("local-network probe finished")
            audio.start()
            log("keep-alive audio started")
            runHost()

            // Runs alongside the host: it only proves whether this container can
            // both publish and receive, so it must not delay advertising.
            let verdict = await Task.detached(priority: .utility) {
                ProbeSelfTest().run()
            }.value
            log(verdict)
            refreshLines()
        }

        pinDeadline?.cancel()
        pinDeadline = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 45 * 1_000_000_000)
            guard let self, self.running, self.pin == nil else { return }
            self.log("no PIN after 45s — host is up but no client reached the PIN stage")
        }
    }

    func stop() {
        pinDeadline?.cancel()
        pinDeadline = nil
        stopHeartbeat()
        netService?.stop()
        netService = nil
        audio.stop()
        running = false
        UIApplication.shared.isIdleTimerDisabled = false
        if phase != .paired { phase = .idle }
        log("stopped by user")
    }

    func resetIdentity() {
        Self.storedAltIRK = ""
        identityState = "new"
        try? FileManager.default.removeItem(atPath: pairingFilePath)
        log("host identity cleared — next start advertises as a new host")
    }

    func replayPIN() {
        guard let pin else { return }
        announce(pin)
    }

    func refreshLines() {
        lines = ProbeLog.shared.snapshot()
    }

    func clearLog() {
        ProbeLog.shared.clear()
        lines = []
    }

    // MARK: - Host

    /// Writes a line every five seconds while the host is up.
    ///
    /// This is the direct answer to "is LiveContainer freezing the guest while
    /// the user is in Settings": if the beats keep coming with the same spacing
    /// while the app reports `background`, the process kept running and the
    /// missing PIN is not a suspension problem.
    private func startHeartbeat() {
        heartbeat?.cancel()
        let began = Date()
        heartbeat = Task { [weak self] in
            var tick = 0
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 5 * 1_000_000_000)
                guard let self, self.running else { return }
                tick += 1
                self.log("heartbeat #\(tick) t=\(Int(Date().timeIntervalSince(began)))s state=\(self.appStateText()) pin=\(self.pin == nil ? "none" : "shown")")
            }
        }
    }

    private func stopHeartbeat() {
        heartbeat?.cancel()
        heartbeat = nil
        for observer in appStateObservers {
            NotificationCenter.default.removeObserver(observer)
        }
        appStateObservers.removeAll()
    }

    private func appStateText() -> String {
        switch UIApplication.shared.applicationState {
        case .active: return "active"
        case .inactive: return "inactive"
        case .background: return "background"
        @unknown default: return "unknown"
        }
    }

    private func installAppStateObservers() {
        guard appStateObservers.isEmpty else { return }
        let center = NotificationCenter.default
        let names: [(Notification.Name, String)] = [
            (UIApplication.didBecomeActiveNotification, "didBecomeActive"),
            (UIApplication.willResignActiveNotification, "willResignActive"),
            (UIApplication.didEnterBackgroundNotification, "didEnterBackground"),
            (UIApplication.willEnterForegroundNotification, "willEnterForeground"),
        ]
        for (name, label) in names {
            let observer = center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor in self?.log("app \(label)") }
            }
            appStateObservers.append(observer)
        }
    }

    private func log(_ text: String) {
        ProbeLog.shared.append(text)
        lines = ProbeLog.shared.snapshot()
    }

    private func runHost() {
        let bind = bindAddress
        let name = activeHostName.isEmpty ? Self.freshHostName() : activeHostName
        let model = hostModel
        let outPath = pairingFilePath
        let altIRK = Self.storedAltIRK
        nonisolated(unsafe) let ctx = UnsafeMutableRawPointer(
            Unmanaged.passRetained(self).toOpaque()
        )

        DispatchQueue.global(qos: .userInitiated).async {
            var attempt = probeRunHostOnce(
                bind: bind, port: Self.fixedPort, name: name, model: model,
                outPath: outPath, altIRK: altIRK, ctx: ctx)

            // Only a bind failure is worth retrying. A failed handshake means a
            // client did connect, and retrying would throw that evidence away.
            if attempt.rc != 0, attempt.message.contains("failed to bind") {
                ProbeLog.shared.append(
                    "bind=\(bind):\(Self.fixedPort) rejected msg=\(attempt.message) — retrying on an ephemeral port")
                attempt = probeRunHostOnce(
                    bind: bind, port: 0, name: name, model: model,
                    outPath: outPath, altIRK: altIRK, ctx: ctx)
            }
            if attempt.rc != 0, attempt.message.contains("failed to bind"), bind != "0.0.0.0" {
                ProbeLog.shared.append(
                    "bind=\(bind) rejected msg=\(attempt.message) — falling back to 0.0.0.0")
                attempt = probeRunHostOnce(
                    bind: "0.0.0.0", port: 0, name: name, model: model,
                    outPath: outPath, altIRK: altIRK, ctx: ctx)
            }

            if attempt.rc == 0, !attempt.issued.isEmpty {
                Self.storedAltIRK = attempt.issued
            }

            DispatchQueue.main.async {
                Unmanaged<ProbePairing>.fromOpaque(ctx).release()
                self.finish(rc: attempt.rc, device: attempt.device,
                            file: attempt.file, message: attempt.message)
            }
        }
    }

    private func finish(rc: Int32, device: String, file: String, message: String) {
        netService?.stop()
        netService = nil
        pinDeadline?.cancel()
        pinDeadline = nil
        stopHeartbeat()
        running = false
        UIApplication.shared.isIdleTimerDisabled = false
        DispatchQueue.main.asyncAfter(deadline: .now() + 5) { [weak self] in
            self?.audio.stop()
        }

        if rc == 0 {
            identityState = Self.storedAltIRK.isEmpty ? "new" : "reused"
            let size = pairingFileSize
            phase = .paired
            lastOutcome = "rc=0 device=\(device.isEmpty ? "?" : device) file=\((file as NSString).lastPathComponent) size=\(size)B"
            log("host returned OK — \(lastOutcome ?? "")")
            if size == 0 {
                phase = .failed
                lastOutcome = "rc=0 but the pairing file is empty"
                log("host returned OK but wrote an empty file")
            }
        } else {
            phase = .failed
            lastOutcome = "rc=\(rc) \(message)"
            log("host returned FAILURE rc=\(rc) msg=\(message)")
        }
    }

    // MARK: - Bonjour

    fileprivate func startAdvertising(serviceID: String, port: Int32, txt: [String: Data]) {
        netService?.stop()
        let service = NetService(
            domain: "",
            type: "_remotepairing-pairable-host._tcp.",
            name: serviceID,
            port: port
        )
        service.setTXTRecord(NetService.data(fromTXTRecord: txt))
        service.delegate = netDelegate
        service.publish()
        // Resolving here would always fail: publish() has not reached
        // mDNSResponder yet, so the lookup comes back ActivityInProgress and
        // logs a misleading "addrs=none". It is started from netServiceDidPublish
        // instead.
        netService = service

        self.serviceID = serviceID
        self.servicePort = port
        phase = .broadcasting
        log("advertising serviceID=\(serviceID) port=\(port) txtKeys=\(txt.keys.sorted())")
    }

    fileprivate func presentPIN(_ value: String) {
        pin = value
        phase = .pinShown
        log("PIN callback fired: \(value)")
        announce(value)
        notifyPIN(value)
    }

    private func announce(_ value: String) {
        AudioServicesPlaySystemSound(kSystemSoundID_Vibrate)
        let digits = value.map(String.init).joined(separator: " ")
        let utterance = AVSpeechUtterance(string: "PIN \(digits)")
        utterance.rate = 0.42
        speech.speak(utterance)
    }

    private func notifyPIN(_ value: String) {
        let content = UNMutableNotificationContent()
        content.title = "Pairing PIN"
        content.body = value
        content.sound = .default
        let request = UNNotificationRequest(
            identifier: "probe-pin-\(value)",
            content: content,
            trigger: nil
        )
        UNUserNotificationCenter.current().add(request)
    }
}

// MARK: - NetService delegate

/// Kept as its own object rather than an extension on the controller so the
/// delegate callbacks stay plain Objective-C methods on a plain NSObject.
private final class ProbeNetServiceDelegate: NSObject, NetServiceDelegate {
    var onPublish: ((String, Int32) -> Void)?
    var onFailure: ((String) -> Void)?
    var onStop: ((String) -> Void)?
    var onResolve: ((String, [String]) -> Void)?
    var onResolveFailed: ((String) -> Void)?

    func netServiceDidPublish(_ sender: NetService) {
        onPublish?(sender.name, Int32(sender.port))
    }

    func netService(_ sender: NetService, didNotPublish errorDict: [String: NSNumber]) {
        onFailure?(errorDict.description)
    }

    func netServiceDidStop(_ sender: NetService) {
        onStop?(sender.name)
    }

    func netServiceDidResolveAddress(_ sender: NetService) {
        onResolve?(sender.hostName ?? "?", ProbeAddress.strings(from: sender.addresses ?? []))
    }

    func netService(_ sender: NetService, didNotResolve errorDict: [String: NSNumber]) {
        onResolveFailed?(errorDict.description)
    }
}

/// Shows the PIN as a banner even while the probe app is in the foreground, so
/// the number is readable on the way back from Settings.
private final class ProbeNotificationDelegate: NSObject, UNUserNotificationCenterDelegate {
    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        completionHandler([.banner, .sound, .list])
    }
}

// MARK: - C callbacks

private let probeReadyCallback: ALPairReadyCb = { ctx, serviceID, port, keys, vals, count in
    guard let ctx, let serviceID else { return }
    let controller = Unmanaged<ProbePairing>.fromOpaque(ctx).takeUnretainedValue()
    let id = String(cString: serviceID)

    var txt: [String: Data] = [:]
    if let keys, let vals {
        for index in 0..<Int(count) {
            guard let key = keys[index], let value = vals[index] else { continue }
            txt[String(cString: key)] = Data(String(cString: value).utf8)
        }
    }
    Task { @MainActor in
        ProbeLog.shared.append("listener ready serviceID=\(id) port=\(port) txtKeys=\(txt.keys.sorted())")
        controller.startAdvertising(serviceID: id, port: Int32(port), txt: txt)
        controller.refreshLines()
    }
}

private let probePinCallback: ALPairPinCb = { pin, ctx in
    guard let ctx, let pin else { return }
    let controller = Unmanaged<ProbePairing>.fromOpaque(ctx).takeUnretainedValue()
    let value = String(cString: pin)
    // Log from the callback thread: the main queue can be suspended while the
    // user is inside Settings, which is exactly when this fires.
    ProbeLog.shared.append("PIN callback (background thread): \(value)")
    Task { @MainActor in
        controller.presentPIN(value)
    }
}

private func probeCStr(_ pointer: UnsafeMutablePointer<CChar>?) -> String {
    guard let pointer else { return "" }
    return String(cString: pointer)
}

private struct ProbeHostAttempt {
    var rc: Int32 = -1
    var device = ""
    var file = ""
    var message = ""
    var issued = ""
}

/// One blocking `al_pairing_run_host` call. Kept as a free function so the
/// retry logic in `runHost` stays readable and never runs on the main actor.
private func probeRunHostOnce(
    bind: String,
    port: UInt16,
    name: String,
    model: String,
    outPath: String,
    altIRK: String,
    ctx: UnsafeMutableRawPointer
) -> ProbeHostAttempt {
    ProbeLog.shared.append(
        "calling al_pairing_run_host bind=\(bind):\(port) name=\(name) identity=\(altIRK.isEmpty ? "new" : "reused")")

    var result = ALPairResult()
    let rc = bind.withCString { bindC in
        name.withCString { nameC in
            model.withCString { modelC in
                outPath.withCString { outC in
                    altIRK.withCString { irkC in
                        al_pairing_run_host(
                            bindC, port, nameC, modelC, outC, irkC,
                            probeReadyCallback, probePinCallback, ctx, &result)
                    }
                }
            }
        }
    }

    var attempt = ProbeHostAttempt(rc: rc)
    attempt.device = probeCStr(result.device_name)
    attempt.file = probeCStr(result.pairing_file_path)
    attempt.message = probeCStr(result.error)
    attempt.issued = probeCStr(result.host_alt_irk_hex)
    al_pairing_result_free(&result)
    return attempt
}
