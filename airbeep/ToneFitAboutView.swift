import SwiftUI
import UIKit

struct ToneFitAboutView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var showingAdvanced = false
    @State private var showingAirliftSetup = false
    @State private var showingBackupFiles = false
    /// ShareLink takes its item when the view is built, so the text has to be
    /// state that is refreshed after a clear — not a direct call to exportText().
    @State private var exportedLog = ToneFitLog.shared.exportText()
    @State private var logCleared = false
    @State private var diskLogging = ToneFitLog.shared.diskLoggingEnabled
    @State private var sourceCopied = false

    private let repositoryURL = "https://github.com/GeekinGH/ToneFit"
    private let sourceURL = "https://raw.githubusercontent.com/GeekinGH/ToneFit/main/altstore-source.json"
    private let licenseURL = "https://github.com/GeekinGH/ToneFit/blob/main/LICENSE"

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
                            Text("This device: \(SystemCompatibility.currentVersionDescription)")
                            Text(SystemCompatibility.supportDescription)
                                .foregroundStyle(
                                    SystemCompatibility.support == .supported ? Color.green : Color.orange
                                )
                            Text("Verified range: \(SystemCompatibility.supportedRangeDescription)")
                            Text("An unverified version can still be tried from the home screen — the actual file read is the final test.")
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

                Section("Loopback Settings") {
                    Button {
                        showingAdvanced = true
                    } label: {
                        Label("Loopback Settings", systemImage: "network")
                    }
                    Text("Set a custom device IP for the loopback connection, and inspect the live network interfaces.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }

                Section("Runtime Log") {
                    Toggle("Save log to disk", isOn: $diskLogging)
                        .onChange(of: diskLogging) { _, value in
                            ToneFitLog.shared.diskLoggingEnabled = value
                            exportedLog = ToneFitLog.shared.exportText()
                        }
                    Text("Off by default: recent events stay in memory so you can still export them, but nothing is written to disk. A failed operation automatically saves the recent events for troubleshooting.")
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

                // A shared IPA carries no README, so the attribution and the
                // two addresses have to live inside the app itself.
                Section("About & License") {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("ToneFit is a modified version of AirBeep (GPL-3.0). Original work © the AirBeep authors; ToneFit modifications © 2026 ToneFit contributors. First ToneFit change 2026-11-28, latest changes 2026-11-30.")
                        Text("This program comes with ABSOLUTELY NO WARRANTY. It is free software distributed under the GNU General Public License v3.0, and you may redistribute it under the same licence.")
                        if let url = URL(string: licenseURL) {
                            Link("Read the GPL-3.0 licence", destination: url)
                        }
                    }
                    .font(.footnote)
                    .foregroundStyle(.secondary)

                    if let url = URL(string: repositoryURL) {
                        Link(destination: url) {
                            Label("GitHub repository", systemImage: "chevron.left.forwardslash.chevron.right")
                        }
                        Text("Source code and releases. If you received this IPA from someone else, this is where updates come from.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }

                    VStack(alignment: .leading, spacing: 6) {
                        Text("AltStore / SideStore source")
                        Text(sourceURL)
                            .font(.caption.monospaced())
                            .textSelection(.enabled)
                            .foregroundStyle(.secondary)
                        Button {
                            UIPasteboard.general.string = sourceURL
                            sourceCopied = true
                        } label: {
                            Label(sourceCopied ? "Source URL copied" : "Copy source URL",
                                  systemImage: sourceCopied ? "checkmark.circle.fill" : "doc.on.doc")
                        }
                        .buttonStyle(.bordered)
                        .font(.footnote)
                        Text("Paste this URL into your sideloading app to add the source. If the source cannot be added in your region, download the IPA from Releases on the repository page instead.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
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
