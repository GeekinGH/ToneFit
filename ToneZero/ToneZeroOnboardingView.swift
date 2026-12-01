import SwiftUI
import Network

/// First-run setup wizard. It walks a new install through the same operations
/// the home screen offers, in the order that makes them work: understand the
/// legal context, confirm the transport (Wi-Fi + loopback tunnel), pair the
/// device, back up the originals, silence them, then verify.
///
/// The wizard deliberately reuses `CallRecordingToneService` instead of
/// reimplementing any tone logic — every button calls the same method the home
/// screen uses, so there is a single code path for backup/silence/check.
/// It can be skipped at any time and restarted from Settings.
struct ToneZeroOnboardingView: View {
    @ObservedObject private var service = CallRecordingToneService.shared
    @Environment(\.dismiss) private var dismiss

    @State private var step: Step = .welcome
    @State private var showingAirliftSetup = false
    @State private var pairingReady = false
    /// Each step keeps its own result. The home screen's shared messages can
    /// be cleared by a refresh, so the wizard must not depend on them.
    @State private var backupMessage: String?
    @State private var backupError: String?
    @State private var silenceMessage: String?
    @State private var silenceError: String?
    @State private var checkMessage: String?
    @State private var checkError: String?
    /// Triggers a re-read when Wi-Fi or the VPN changes while the wizard is
    /// open. It is only a trigger: the decision still comes from the interface
    /// table, because `NWPath` reports the Wi-Fi path as unsatisfied once the
    /// loopback VPN owns the default route.
    @State private var pathMonitor: NWPathMonitor?

    private enum Step: Int, CaseIterable {
        case welcome, environment, pairing, backup, silence, check, done
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 18) {
                progress
                if service.isSystemPatched {
                    patchedNotice
                }
                ScrollView { stage }
                // Pinned above the buttons so it stays visible on a long step.
                if service.isBusy {
                    busyCard
                }
                Spacer(minLength: 4)
                controls
            }
            .padding(20)
            .background(Color(.systemGroupedBackground))
            .navigationTitle("Setup")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    // Skip stays live on a patched release: the wizard cannot
                    // do anything there, and trapping the user inside it would
                    // be worse than letting them close it.
                    Button("Skip") { finish() }
                        .disabled(service.isBusy)
                }
            }
            .sheet(isPresented: $showingAirliftSetup, onDismiss: {
                refreshPairing()
                service.refreshNetworkState()
            }) {
                ToneZeroAirliftSetupView()
            }
            .onAppear {
                service.setAlertsSuppressed(true)
                refreshPairing()
                service.refreshNetworkState()
                startPathMonitor()
            }
            .onDisappear {
                stopPathMonitor()
                service.setAlertsSuppressed(false)
            }
        }
    }

    // MARK: - Progress

    /// Same card as the home screen. The wizard runs the very same service
    /// calls, and that service publishes the current stage the whole way
    /// ("Reading the original tones…", "Writing silence to the device…"), but
    /// the wizard used to render none of it: the button simply greyed out, so a
    /// slow tunnel looked like a dead tap.
    private var busyCard: some View {
        HStack(spacing: 12) {
            ProgressView()
                .progressViewStyle(.circular)
                .tint(.orange)
            VStack(alignment: .leading, spacing: 3) {
                Text(service.busyMessage ?? String(localized: "Working…"))
                    .font(.headline)
                Text("Working… keep ToneZero open.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(Color.orange.opacity(0.12), in: .rect(cornerRadius: 16))
        .accessibilityElement(children: .combine)
    }

    /// Shown on a release where Apple closed the file channel. The wizard stays
    /// browsable — reading what it would do is harmless — but every action is
    /// disabled, because the first one that ran would move a tone out of its
    /// folder with no way to put it back.
    private var patchedNotice: some View {
        VStack(alignment: .leading, spacing: 6) {
            Label("This iOS release cannot be used", systemImage: "xmark.octagon.fill")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.red)

            Text(
                String(
                    format: String(localized: "%@ is past the release where Apple closed the file channel, so none of these steps can run. If the tones are silenced and you want the originals back, change the system language once (Settings › General › Language & Region)."),
                    SystemCompatibility.currentVersionDescription
                )
            )
            .font(.footnote)
            .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(Color.red.opacity(0.12), in: .rect(cornerRadius: 14))
    }

    private var progress: some View {
        VStack(spacing: 6) {
            HStack {
                Text("Step \(step.rawValue + 1) of \(Step.allCases.count)")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                Spacer()
            }
            ProgressView(value: Double(step.rawValue + 1), total: Double(Step.allCases.count))
                .tint(.orange)
        }
    }

    // MARK: - Stages

    @ViewBuilder
    private var stage: some View {
        switch step {
        case .welcome: welcomeStage
        case .environment: environmentStage
        case .pairing: pairingStage
        case .backup: backupStage
        case .silence: silenceStage
        case .check: checkStage
        case .done: doneStage
        }
    }

    private var welcomeStage: some View {
        VStack(alignment: .leading, spacing: 14) {
            Image(systemName: "waveform.slash")
                .font(.system(size: 44, weight: .semibold))
                .foregroundStyle(.orange)
            Text("Welcome to ToneZero")
                .font(.title2.bold())
            Text("ToneZero silences the two beeps iOS plays when a call recording starts and ends. It saves the original sounds first, so you can restore them at any time. Recording itself keeps working.")
                .font(.body)
                .foregroundStyle(.secondary)

            VStack(alignment: .leading, spacing: 6) {
                Label("Legal notice", systemImage: "exclamationmark.shield.fill")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.orange)
                Text("In some jurisdictions the law requires the other party to be notified of a call recording. Disabling the disclosure tone may break that requirement. Use only where lawful and with any required consent — you are responsible for compliance where you use this app.")
                    .font(.footnote)
                    .foregroundStyle(.primary)
            }
            .padding(14)
            .background(Color.orange.opacity(0.10), in: .rect(cornerRadius: 14))
        }
    }

    private var environmentStage: some View {
        VStack(alignment: .leading, spacing: 14) {
            Image(systemName: "network")
                .font(.system(size: 40, weight: .semibold))
                .foregroundStyle(.orange)
            Text("Connect the device")
                .font(.title3.bold())
            Text("Every tone operation reads or writes files on the iPhone through the LocalDevVPN loopback tunnel. That tunnel needs Wi-Fi — it does not work over cellular.")
                .font(.body)
                .foregroundStyle(.secondary)

            VStack(alignment: .leading, spacing: 10) {
                requirementRow(
                    title: "Wi-Fi",
                    ok: service.wifiUp,
                    detail: "Connect to a Wi-Fi network."
                )
                requirementRow(
                    title: "Loopback tunnel",
                    ok: service.tunnelUp,
                    detail: "Open LocalDevVPN and tap Connect."
                )
            }
            .padding(14)
            .background(Color(.secondarySystemGroupedBackground), in: .rect(cornerRadius: 14))

            // No "Check again" button here on purpose. Both rows follow the
            // interface table and refresh themselves while this screen is open,
            // and pairing — which any real probe needs — happens in the next
            // step, so a tap could only ever answer "not paired yet".
            Text("Turning Wi-Fi or the VPN on or off while this screen is open updates both rows automatically.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private func requirementRow(title: LocalizedStringKey, ok: Bool, detail: LocalizedStringKey) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: ok ? "checkmark.circle.fill" : "circle")
                .foregroundStyle(ok ? .green : .secondary)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.subheadline.weight(.semibold))
                if !ok { Text(detail).font(.footnote).foregroundStyle(.secondary) }
            }
        }
    }

    private var pairingStage: some View {
        VStack(alignment: .leading, spacing: 14) {
            Image(systemName: "link.badge.plus")
                .font(.system(size: 40, weight: .semibold))
                .foregroundStyle(.orange)
            Text("Pair this iPhone")
                .font(.title3.bold())
            Text("Pairing lets ToneZero reach the system tone files. On iOS 27+ you can pair on the device itself in Settings › Developer Mode; first enter the phone's unlock passcode, then the pairing code appears in ToneZero.")
                .font(.body)
                .foregroundStyle(.secondary)

            HStack(spacing: 8) {
                Image(systemName: pairingReady ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(pairingReady ? .green : .secondary)
                Text(pairingReady ? "Pairing file found" : "No pairing file yet")
                    .font(.subheadline)
            }

            Button {
                showingAirliftSetup = true
            } label: {
                Label("Open Airlift Setup", systemImage: "gearshape")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .tint(.orange)
            .controlSize(.large)
            Button {
                refreshPairing()
            } label: {
                Label("Refresh pairing status", systemImage: "arrow.clockwise")
            }
            .buttonStyle(.bordered)
            Text("Pairing writes the file in the background. Refresh after importing one, or after pairing finishes.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private var backupStage: some View {
        VStack(alignment: .leading, spacing: 14) {
            Image(systemName: "square.and.arrow.down.fill")
                .font(.system(size: 40, weight: .semibold))
                .foregroundStyle(.orange)
            Text("Back up the originals")
                .font(.title3.bold())
            Text("ToneZero reads the original beeps and saves a copy before changing anything. If a copy already exists this step is already done.")
                .font(.body)
                .foregroundStyle(.secondary)

            if service.backupReady {
                Label("Backup already exists", systemImage: "checkmark.circle.fill")
                    .foregroundStyle(.green)
            }
            if let message = backupMessage {
                Text(message).font(.footnote).foregroundStyle(.green)
            }
            // Hidden once a usable backup appears: an import can fix the state
            // without this step running again, and a stale error would then sit
            // above a green "backup already exists".
            if let error = backupError, !service.backupReady {
                Text(error).font(.footnote).foregroundStyle(.orange)
                // The advice has to match the reason. "Retry" is a lie when
                // the device holds silence: no retry can produce an original.
                Text(
                    service.backupGap == .deviceSilentWithoutOriginals
                        ? String(localized: "Retrying cannot help here — there is no original left on this device. Import a copy you kept, or let iOS rebuild the tones, then come back to this step.")
                        : String(localized: "Nothing has been changed. Reconnect and retry, or import a copy you kept.")
                )
                .font(.footnote)
                .foregroundStyle(.secondary)
            }
            if service.backupGap != .none, !service.backupReady {
                ToneZeroBackupRecovery()
            }
            Button {
                backupMessage = nil
                backupError = nil
                Task {
                    await service.backupOriginalTones()
                    backupMessage = service.successMessage
                    backupError = service.lastError
                }
            } label: {
                Label(
                    backupError == nil
                        ? (service.backupReady ? "Back up again" : "Back Up Original Tones")
                        : "Retry backup",
                    systemImage: "square.and.arrow.down.fill"
                )
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .tint(.orange)
            .controlSize(.large)
            .disabled(service.isBusy || service.isSystemPatched)
        }
    }

    private var silenceStage: some View {
        VStack(alignment: .leading, spacing: 14) {
            Image(systemName: "speaker.slash.fill")
                .font(.system(size: 40, weight: .semibold))
                .foregroundStyle(.orange)
            Text("Apply the silence")
                .font(.title3.bold())
            Text("ToneZero writes silent files matched to the originals' format and length. It refuses to write if an original no longer matches its backup.")
                .font(.body)
                .foregroundStyle(.secondary)

            if let message = silenceMessage {
                Text(message).font(.footnote).foregroundStyle(.green)
            }
            if let error = silenceError {
                Text(error).font(.footnote).foregroundStyle(.orange)
                Text("Silence was not applied. Retry, or tap Skip and handle it from the home screen. Nothing was changed by a failed attempt.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            Button {
                silenceMessage = nil
                silenceError = nil
                Task {
                    await service.applySilentTone()
                    if service.pendingMismatch != nil {
                        service.clearMismatch()
                        silenceError = String(
                            localized: "The tone no longer matches its backup. Skip this step and choose what to do on the home screen."
                        )
                    } else {
                        silenceMessage = service.successMessage
                        silenceError = service.lastError
                    }
                }
            } label: {
                Label(
                    silenceError == nil ? "Silence recording tone" : "Retry silence",
                    systemImage: "speaker.slash.fill"
                )
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .tint(.orange)
            .controlSize(.large)
            .disabled(service.isBusy || service.isSystemPatched)

            if service.backupGap != .none, !service.backupReady {
                ToneZeroBackupRecovery(
                    allowsUnbackedWrite: true,
                    onUnbackedWrite: {
                        silenceMessage = nil
                        silenceError = nil
                        Task {
                            await service.applySilentToneWithoutBackup()
                            silenceMessage = service.successMessage
                            silenceError = service.lastError
                        }
                    }
                )
            }
        }
    }

    private var checkStage: some View {
        VStack(alignment: .leading, spacing: 14) {
            Image(systemName: "checkmark.seal.fill")
                .font(.system(size: 40, weight: .semibold))
                .foregroundStyle(.orange)
            Text("Check the result")
                .font(.title3.bold())
            Text("Check opens the files and measures the loudest point. A result is silent only when that point is quiet enough — even if another tool wrote the silence.")
                .font(.body)
                .foregroundStyle(.secondary)

            if let message = checkMessage {
                Text(message).font(.footnote).foregroundStyle(.primary)
            }
            if let error = checkError {
                Text(error).font(.footnote).foregroundStyle(.orange)
                Text("Check again, or tap Skip and use Check on the home screen.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            Button {
                checkMessage = nil
                checkError = nil
                Task {
                    await service.verifyToneStatus()
                    checkMessage = service.verificationMessage
                    checkError = service.lastError
                }
            } label: {
                Label(checkError == nil ? "Check tone status" : "Check again",
                      systemImage: "checkmark.seal")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .tint(.orange)
            .controlSize(.large)
            .disabled(service.isBusy || service.isSystemPatched)
        }
    }

    private var doneStage: some View {
        VStack(alignment: .leading, spacing: 14) {
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 48, weight: .semibold))
                .foregroundStyle(.green)
            Text("You're all set")
                .font(.title2.bold())
            Text("Make a short test call to confirm by ear that the beeps are gone and that call recording still works. If the phone restarts later, iOS may restore the tones — just open ToneZero and apply the silence again.")
                .font(.body)
                .foregroundStyle(.secondary)
        }
    }

    // MARK: - Controls

    /// A failed or unrun operation never silently advances the wizard. Skip
    /// remains available in the toolbar for anyone who wants to finish later.
    private var canContinue: Bool {
        switch step {
        case .backup:
            return service.backupReady || (backupMessage != nil && backupError == nil)
        case .silence:
            return silenceMessage != nil && silenceError == nil
        case .check:
            return checkMessage != nil && checkError == nil
        default:
            return true
        }
    }

    private var controls: some View {
        HStack(spacing: 12) {
            if step != .welcome {
                // Navigation stays available on a patched release: only the
                // actions are refused, and walking the steps is how the user
                // finds out what the app would have done.
                Button("Back") { step = Step(rawValue: step.rawValue - 1)! }
                    .buttonStyle(.bordered)
                    .controlSize(.large)
                    .disabled(service.isBusy)
            }
            Spacer()
            if step == .done {
                Button("Finish") { finish() }
                    .buttonStyle(.borderedProminent)
                    .tint(.orange)
                    .controlSize(.large)
            } else {
                Button(step == .check ? "Finish" : "Continue") {
                    if step == .check { finish() }
                    else { step = Step(rawValue: step.rawValue + 1)! }
                }
                .buttonStyle(.borderedProminent)
                .tint(.orange)
                .controlSize(.large)
                .disabled(!canContinue || service.isBusy)
            }
        }
    }

    // MARK: - Helpers

    private func refreshPairing() {
        let path = PairingController.pairingFilePath()
        let size = (try? FileManager.default.attributesOfItem(atPath: path)[.size] as? Int) ?? 0
        pairingReady = size > 0
    }

    /// Starts a generic path monitor purely as a change trigger, so the two
    /// rows update when the user flips Wi-Fi or the VPN and comes back. The
    /// verdict itself is read from the interface table inside the service.
    private func startPathMonitor() {
        guard pathMonitor == nil else { return }
        let monitor = NWPathMonitor()
        monitor.pathUpdateHandler = { _ in
            Task { @MainActor in
                CallRecordingToneService.shared.refreshNetworkState()
            }
        }
        monitor.start(queue: DispatchQueue(label: "com.tonezero.onboarding.path"))
        pathMonitor = monitor
    }

    private func stopPathMonitor() {
        pathMonitor?.cancel()
        pathMonitor = nil
    }

    private func finish() {
        // Keep the wizard's results on its own screen only. Without this, a
        // just-failed step could pop an old global alert on the home screen.
        service.clearTransientFeedback()
        ToneZeroOnboarding.markDone()
        dismiss()
    }
}

/// Persists whether the first-run wizard has been completed or skipped.
enum ToneZeroOnboarding {
    private static let key = "ToneZeroOnboardingDone"

    static var isDone: Bool {
        UserDefaults.standard.bool(forKey: key)
    }

    static func markDone() {
        UserDefaults.standard.set(true, forKey: key)
    }

    static func reset() {
        UserDefaults.standard.removeObject(forKey: key)
    }
}

#Preview {
    ToneZeroOnboardingView()
}
