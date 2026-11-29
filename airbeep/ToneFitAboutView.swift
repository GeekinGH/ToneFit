import SwiftUI

struct ToneFitAboutView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var showingAdvanced = false
    @State private var showingAirliftSetup = false
    @State private var showingBackupFiles = false
    /// ShareLink takes its item when the view is built, so the text has to be
    /// state that is refreshed after a clear — not a direct call to exportText().
    @State private var exportedLog = ToneFitLog.shared.exportText()
    @State private var logCleared = false

    var body: some View {
        NavigationStack {
            List {
                Section("Introduction") {
                    VStack(alignment: .leading, spacing: 14) {
                        Text("ToneFit silences the two beeps played at the start and end of a call recording. It saves the original sounds first, and you can restore them whenever you want. Recording itself keeps working.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)

                        introPoint(
                            "Made for this device",
                            "Instead of writing a fixed silence file, ToneFit reads the original beep on this iPhone and makes a matching silent one, so recording does not break."
                        )
                        introPoint(
                            "Checked before writing",
                            "Before any change, ToneFit checks that the original still matches the backup. If it does not, nothing is written. A file that is already silent is never saved as an original."
                        )
                        introPoint(
                            "Check means listen for sound",
                            "Check opens the file and measures its loudest point. It counts as silent only when that point is quiet enough, even if another tool wrote the silence."
                        )
                        Text("The periodic tone during a long recording lives on a read-only system volume and cannot be changed.")
                            .font(.footnote)
                            .foregroundStyle(.tertiary)

                        VStack(alignment: .leading, spacing: 2) {
                            Text("Supported system: \(SystemCompatibility.supportedRangeDescription)")
                            Text("Later system versions cannot be supported.")
                        }
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    }
                }

                Section("Pairing & Files") {
                    Button {
                        showingAirliftSetup = true
                    } label: {
                        Label("Airlift Setup", systemImage: "link.badge.plus")
                    }
                    Text("Check the loopback connection, pair again, or import a different pairing file at any time.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)

                    Button {
                        showingBackupFiles = true
                    } label: {
                        Label("Backup Files", systemImage: "externaldrive")
                    }
                    Text("Inspect the original-tone backup and the pairing file, open their folder, or export everything as a ZIP.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }

                Section("Advanced") {
                    Button {
                        showingAdvanced = true
                    } label: {
                        Label("Advanced Settings", systemImage: "slider.horizontal.3")
                    }
                    Text("Set a custom device IP for the loopback connection, and inspect the live network interfaces.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }

                Section("Runtime Log") {
                    Label("Logs include pairing, tunnel and AirLift file operations.", systemImage: "list.bullet.rectangle")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    ShareLink(item: exportedLog) {
                        Label("Export Log", systemImage: "square.and.arrow.up")
                    }
                    Button("Clear Log", role: .destructive) {
                        ToneFitLog.shared.clear()
                        exportedLog = ToneFitLog.shared.exportText()
                        logCleared = true
                    }
                    .font(.footnote)
                    if logCleared {
                        Label("Log cleared", systemImage: "checkmark.circle.fill")
                            .font(.footnote)
                            .foregroundStyle(.green)
                    }
                }

            }
            .onAppear { exportedLog = ToneFitLog.shared.exportText() }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") {
                        dismiss()
                    }
                }
            }
            .sheet(isPresented: $showingAdvanced) {
                ToneFitAdvancedSettingsView()
            }
            .sheet(isPresented: $showingAirliftSetup) {
                ToneFitAirliftSetupView()
            }
            .sheet(isPresented: $showingBackupFiles) {
                ToneFitBackupView()
            }
        }
    }

    /// One introduction item: a short label plus a paragraph of detail. The
    /// label stays in body text so the three design points can be skimmed.
    private func introPoint(_ title: LocalizedStringKey, _ detail: LocalizedStringKey) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.subheadline.weight(.semibold))
            Text(detail)
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
    }
}

#Preview {
    ToneFitAboutView()
}
