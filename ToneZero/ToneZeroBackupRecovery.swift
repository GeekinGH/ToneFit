import SwiftUI
import UniformTypeIdentifiers

/// Picks original tone files from anywhere the system file picker can reach and
/// hands them to the service for validation.
///
/// This exists because the folder route does not always exist: inside a
/// container-based loader (LiveContainer and similar) the app never shows up in
/// Files, so "drop the files into ToneZeroBackups" is advice the user cannot
/// follow. The picker is out-of-process, so it does not depend on the app's own
/// Documents being visible.
struct ToneZeroBackupImportButton: View {
    @ObservedObject private var service = CallRecordingToneService.shared

    @State private var showingImporter = false
    @State private var outcome: ToneBackupImportOutcome?

    /// Explicit so the view can be built from another file: a struct with
    /// private stored properties does not expose its memberwise initializer.
    init() {}

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Button {
                showingImporter = true
            } label: {
                Label("Import a backup", systemImage: "square.and.arrow.down.on.square")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .tint(.orange)
            .controlSize(.large)
            .disabled(service.isBusy)

            if let outcome {
                ForEach(outcome.items) { item in
                    HStack(alignment: .top, spacing: 8) {
                        Image(systemName: item.accepted ? "checkmark.circle.fill" : "xmark.circle.fill")
                            .foregroundStyle(item.accepted ? Color.green : Color.orange)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(item.name)
                                .font(.footnote.monospaced())
                            if let reason = item.reason {
                                Text(reason)
                                    .font(.footnote)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                }
                if outcome.acceptedCount > 0 {
                    Text(
                        service.backupReady
                            ? String(localized: "The backup is complete. Nothing else is needed here.")
                            : String(
                                format: String(localized: "Imported, but still missing: %@."),
                                service.missingBackupSummary
                              )
                    )
                    .font(.footnote)
                    .foregroundStyle(service.backupReady ? Color.green : Color.orange)
                }
            }
        }
        .fileImporter(
            isPresented: $showingImporter,
            allowedContentTypes: [.audio, .data, .folder],
            allowsMultipleSelection: true
        ) { result in
            switch result {
            case .success(let urls):
                outcome = service.importBackupFiles(from: urls)
            case .failure(let error):
                outcome = ToneBackupImportOutcome(items: [
                    .init(name: "–", accepted: false, reason: error.localizedDescription)
                ])
            }
        }
    }
}

/// The "no usable original backup" panel, shared by the wizard, the home screen
/// and Backup Files so the explanation is written once.
///
/// It says what the state means, offers the only two ways out — import a copy
/// the user kept, or let iOS rebuild the tones by changing the system language
/// once — and never pretends either one already happened.
struct ToneZeroBackupRecovery: View {
    @ObservedObject private var service = CallRecordingToneService.shared
    var showsDismiss = false
    /// Only the screens that also offer the silence action pass this: writing
    /// without a backup is a decision, not a remedy for a missing backup, and
    /// it must not appear where the user is only trying to import one.
    var allowsUnbackedWrite = false
    /// The wizard keeps its own per-step result state, so it passes a closure
    /// instead of letting the service publish into the global alert.
    var onUnbackedWrite: (() -> Void)? = nil

    init(
        showsDismiss: Bool = false,
        allowsUnbackedWrite: Bool = false,
        onUnbackedWrite: (() -> Void)? = nil
    ) {
        self.showsDismiss = showsDismiss
        self.allowsUnbackedWrite = allowsUnbackedWrite
        self.onUnbackedWrite = onUnbackedWrite
    }

    private var title: LocalizedStringKey {
        switch service.backupGap {
        case .deviceSilentWithoutOriginals:
            return "There is no original left to back up"
        case .unreadableRequiredTone:
            return "The originals could not be read"
        case .none:
            return "No usable backup"
        }
    }

    private var message: String {
        switch service.backupGap {
        case .deviceSilentWithoutOriginals:
            return String(localized: "The tones on this iPhone are already silent, so there is nothing to copy. Check, preview and restore all need a real original, so they stay unavailable until one is back. This can happen after a reinstall, or if another tool silenced the tones.")
        case .unreadableRequiredTone:
            return String(localized: "At least one required tone could not be read, so the backup is incomplete. Nothing was written. Retrying after reconnecting can work; importing a copy you kept works too.")
        case .none:
            return ""
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label(title, systemImage: "externaldrive.badge.questionmark")
                .font(.headline)
                .foregroundStyle(.orange)

            if !message.isEmpty {
                Text(message)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }

            if !service.missingBackupSummary.isEmpty {
                Text(String(format: String(localized: "Still missing: %@."), service.missingBackupSummary))
                    .font(.footnote.monospaced())
                    .foregroundStyle(.orange)
            }

            ToneZeroBackupImportButton()

            Button {
                service.refreshBackupFromDisk()
            } label: {
                Label("Check the folder again", systemImage: "arrow.clockwise")
            }
            .buttonStyle(.bordered)
            .font(.subheadline)
            .disabled(service.isBusy)

            Text("These must be named StartDisclosureWithTone.m4a, StartDisclosure.caf and StopDisclosure.caf, and must contain sound — a silent file cannot stand in for an original.")
                .font(.footnote)
                .foregroundStyle(.secondary)

            Text("No copy at all? Change the system language once (Settings › General › Language & Region) and iOS rebuilds the tones itself. Come back, back them up, and only then silence them.")
                .font(.footnote)
                .foregroundStyle(.tertiary)

            if allowsUnbackedWrite, service.offersUnbackedWrite {
                Button {
                    if let onUnbackedWrite {
                        onUnbackedWrite()
                    } else {
                        Task { await service.applySilentToneWithoutBackup() }
                    }
                } label: {
                    Label("Silence anyway, without a backup", systemImage: "exclamationmark.triangle")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .disabled(service.isBusy || service.isSystemPatched)

                Text("This writes silence with no copy of the originals, so getting them back later needs a system language change. Offered once; the next attempt asks again.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }

            if showsDismiss {
                Button("Dismiss") { service.clearBackupGap() }
                    .buttonStyle(.bordered)
                    .font(.subheadline)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(Color.orange.opacity(0.12), in: .rect(cornerRadius: 16))
    }
}
