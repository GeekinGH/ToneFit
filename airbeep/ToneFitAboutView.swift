import SwiftUI

struct ToneFitAboutView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var showingAdvanced = false
    @State private var showingAirliftSetup = false
    @State private var showingBackupFiles = false

    var body: some View {
        NavigationStack {
            List {
                Section {
                    VStack(spacing: 12) {
                        Image(systemName: "waveform.badge.mic")
                            .font(.system(size: 42, weight: .semibold))
                            .foregroundStyle(.orange)
                            .frame(width: 78, height: 78)
                            .background(.orange.opacity(0.12), in: .circle)

                        Text("ToneFit")
                            .font(.title2.bold())
                        Text(versionText)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
                }

                Section("Introduction") {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("ToneFit detects the exact format and duration of your device's call-recording disclosure tones, generates matching silent tones, and restores the originals on demand. Back up before the first change so the originals are always recoverable.")
                        Text("Supported system: \(SystemCompatibility.supportedRangeDescription)")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                        Text("Later system versions cannot be supported.")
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
            .navigationTitle("About ToneFit")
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

    /// Marketing version plus build number, e.g. `Version 2.5.1 (9)`.
    ///
    /// Built with String(format:) rather than SwiftUI interpolation so the
    /// lookup key is the literal "%@" form present in both catalogs.
    private var versionText: String {
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
        let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? ""
        return String(format: String(localized: "Version %@ (%@)"), version, build)
    }
}

#Preview {
    ToneFitAboutView()
}
