import SwiftUI

struct ToneFitAboutView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var showingAdvanced = false
    @State private var showingAirliftSetup = false
    @State private var showingBackupFiles = false

    var body: some View {
        NavigationStack {
            List {
                Section("Introduction") {
                    VStack(alignment: .leading, spacing: 14) {
                        introPoint(
                            "Spec-matched silence",
                            "ToneFit reads the disclosure tones on this device, detects their exact format, and generates silence with the same codec, sample rate, channels and frame count — so call recording keeps working."
                        )
                        introPoint(
                            "Backup-hash gate",
                            "Before writing, a SHA-256 check confirms each original still matches its backup, and a file that is already silent is never stored as an original. If they differ, nothing is written."
                        )
                        introPoint(
                            "Judged by waveform",
                            "Check decodes the tone into a waveform and measures its peak level; at or below −60 dBFS it is silent. Silence written by another tool is recognized too."
                        )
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
                    ShareLink(item: ToneFitLog.shared.exportText()) {
                        Label("Export Log", systemImage: "square.and.arrow.up")
                    }
                    Button("Clear Log", role: .destructive) {
                        ToneFitLog.shared.clear()
                    }
                    .font(.footnote)
                }

            }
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
