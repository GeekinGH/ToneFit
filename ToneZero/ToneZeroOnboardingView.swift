import SwiftUI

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
    @State private var didRunBackup = false
    @State private var didRunSilence = false
    @State private var didRunCheck = false

    private enum Step: Int, CaseIterable {
        case welcome, environment, pairing, backup, silence, check, done
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 18) {
                progress
                ScrollView { stage }
                Spacer(minLength: 4)
                controls
            }
            .padding(20)
            .background(Color(.systemGroupedBackground))
            .navigationTitle("Setup")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Skip") { finish() }
                }
            }
            .sheet(isPresented: $showingAirliftSetup, onDismiss: {
                refreshPairing()
                service.refresh()
            }) {
                ToneZeroAirliftSetupView()
            }
        }
    }

    // MARK: - Progress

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
                    ok: service.readiness != .noWiFi,
                    detail: "Connect to a Wi-Fi network."
                )
                requirementRow(
                    title: "Loopback tunnel",
                    ok: service.readiness == .unknown,
                    detail: "Open LocalDevVPN and tap Connect."
                )
            }
            .padding(14)
            .background(Color(.secondarySystemGroupedBackground), in: .rect(cornerRadius: 14))

            if service.readiness != .unknown {
                Text(service.readiness.blockedMessage)
                    .font(.footnote)
                    .foregroundStyle(.orange)
            }
            Button {
                service.refreshNetworkState()
            } label: {
                Label("Check again", systemImage: "arrow.clockwise")
            }
            .buttonStyle(.bordered)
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
                Label("Check again", systemImage: "arrow.clockwise")
            }
            .buttonStyle(.bordered)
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
            if let message = service.successMessage, didRunBackup {
                Text(message).font(.footnote).foregroundStyle(.green)
            }
            if let error = service.lastError, didRunBackup {
                Text(error).font(.footnote).foregroundStyle(.orange)
            }
            Button {
                didRunBackup = true
                Task { await service.backupOriginalTones() }
            } label: {
                Label(service.backupReady ? "Back up again" : "Back Up Original Tones",
                      systemImage: "square.and.arrow.down.fill")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .tint(.orange)
            .controlSize(.large)
            .disabled(service.isBusy)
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

            if let error = service.lastError, didRunSilence {
                Text(error).font(.footnote).foregroundStyle(.orange)
            }
            Button {
                didRunSilence = true
                Task { await service.applySilentTone() }
            } label: {
                Label("Silence recording tone", systemImage: "speaker.slash.fill")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .tint(.orange)
            .controlSize(.large)
            .disabled(service.isBusy)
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

            if let message = service.verificationMessage, didRunCheck {
                Text(message).font(.footnote).foregroundStyle(.primary)
            }
            Button {
                didRunCheck = true
                Task { await service.verifyToneStatus() }
            } label: {
                Label("Check tone status", systemImage: "checkmark.seal")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .tint(.orange)
            .controlSize(.large)
            .disabled(service.isBusy)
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

    private var controls: some View {
        HStack(spacing: 12) {
            if step != .welcome {
                Button("Back") { step = Step(rawValue: step.rawValue - 1)! }
                    .buttonStyle(.bordered)
                    .controlSize(.large)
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
            }
        }
    }

    // MARK: - Helpers

    private func refreshPairing() {
        let path = PairingController.pairingFilePath()
        let size = (try? FileManager.default.attributesOfItem(atPath: path)[.size] as? Int) ?? 0
        pairingReady = size > 0
    }

    private func finish() {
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
