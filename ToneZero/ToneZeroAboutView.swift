import SwiftUI
import UIKit

struct ToneZeroAboutView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var showingAdvanced = false
    @State private var showingAirliftSetup = false
    @State private var showingBackupFiles = false
    @State private var showingOnboarding = false
    @State private var showingLog = false
    /// ShareLink takes its item when the view is built, so the file has to be
    /// state that is refreshed after a clear — not a direct call inside `body`.
    /// A URL rather than the text itself: a bare string is exported under the
    /// system's generic name for plain text ("文本.txt"), which cannot tell two
    /// runs apart once it is in Files or a chat.
    @State private var exportedLogURL = ToneZeroLog.shared.exportFile()
    @State private var logCleared = false
    @State private var diskLogging = ToneZeroLog.shared.diskLoggingEnabled
    @State private var sourceCopied = false

    private let repositoryURL = "https://github.com/GeekinGH/ToneZero"
    private let sourceURL = "https://raw.githubusercontent.com/GeekinGH/ToneZero/main/altstore-source.json"
    private let licenseURL = "https://github.com/GeekinGH/ToneZero/blob/main/LICENSE"
    private let referenceURL = "https://github.com/jiutinglifeng/ios-calltone-silence"
    private let automationReferenceURL = "https://github.com/YiHoooong/AirliftSilence-iOS"
    private let automationLicenseURL = "https://github.com/YiHoooong/AirliftSilence-iOS/blob/main/LICENSE"

    /// GPL-3.0 §5(a) asks a modified version to state that it was modified and
    /// to give a relevant date. Only the first change needs to be a hand-written
    /// constant — it never changes. "Latest change" used to be hard-coded too,
    /// and it drifted out of date on every release, so the current build's
    /// version is read from the bundle instead: it moves by itself and tells the
    /// reader more than a date they cannot check.
    private enum Revision {
        static let firstChange = "2026-11-28"

        static var current: String {
            let info = Bundle.main.infoDictionary
            let version = info?["CFBundleShortVersionString"] as? String ?? "—"
            let build = info?["CFBundleVersion"] as? String ?? "—"
            return "\(version) (\(build))"
        }
    }

    /// Green inside the verified range, red where the channel is closed, orange
    /// for anything else — the same three states the home card uses.
    private var supportColor: Color {
        switch SystemCompatibility.support {
        case .supported: return .green
        case .patched: return .red
        case .unverified, .knownUnsupported: return .orange
        }
    }

    var body: some View {
        NavigationStack {
            List {
                Section("Introduction") {
                    VStack(alignment: .leading, spacing: 14) {
                        Text("ToneZero silences the two beeps played at the start and end of a call recording. It saves the original sounds first, and you can restore them whenever you want. Recording itself keeps working.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)

                        introPoint(
                            "Made for this device",
                            "Instead of writing a fixed silence file, ToneZero reads the original beep on this iPhone and makes a matching silent one, so recording does not break."
                        )
                        introPoint(
                            "Checked before writing",
                            "Before any change, ToneZero checks that the original still matches the backup. If it does not, nothing is written. A file that is already silent is never saved as an original."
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
                                .foregroundStyle(supportColor)
                            Text("Verified range: \(SystemCompatibility.supportedRangeDescription)")
                            if SystemCompatibility.blocksOperations {
                                Text("Apple fixed the AirTraffic file channel in iOS 27.2. ToneZero will not touch the tone files on this release, because a read cannot be undone here.")
                            } else {
                                Text("An unverified version can still be tried from the home screen — the actual file read is the final test.")
                            }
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
                    Text("Inspect the original-tone backup and the pairing file, play a copy to hear it, read the tones installed on the device now, open their folder, or export everything as a ZIP.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }

                Section("Setup") {
                    Button {
                        showingOnboarding = true
                    } label: {
                        Label("Replay setup guide", systemImage: "list.number")
                    }
                    Text("Walk through pairing, backup, silencing and check again, step by step.")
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
                    Button {
                        showingLog = true
                    } label: {
                        Label("View Log", systemImage: "text.alignleft")
                    }
                    Text("Read the log on the phone — no export, no other app. Each entry is a line; the newest one is at the bottom.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    Toggle("Save log to disk", isOn: $diskLogging)
                        .onChange(of: diskLogging) { _, value in
                            ToneZeroLog.shared.diskLoggingEnabled = value
                            exportedLogURL = ToneZeroLog.shared.exportFile()
                        }
                    Text("Off by default: recent events stay in memory so you can still export them, but nothing is written to disk. A failed operation automatically saves the recent events for troubleshooting.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    if let exportedLogURL {
                        ShareLink(item: exportedLogURL) {
                            Label("Export Log", systemImage: "square.and.arrow.up")
                        }
                    }
                    Button("Clear Log", role: .destructive) {
                        ToneZeroLog.shared.clear()
                        exportedLogURL = ToneZeroLog.shared.exportFile()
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
                        // The dates are arguments, never part of the key. A key
                        // that changes with every release stops matching the
                        // translation and SwiftUI falls back to showing the
                        // English literal — which is exactly how v2.0.6
                        // shipped an untranslated licence notice.
                        Text(String(
                            format: String(localized: "ToneZero is a modified version of AirBeep (GPL-3.0). Original work © the AirBeep authors; ToneZero modifications © 2026 ToneZero contributors. First ToneZero change %@; this build is version %@."),
                            Revision.firstChange,
                            Revision.current
                        ))
                        Text("This program comes with ABSOLUTELY NO WARRANTY. It is free software distributed under the GNU General Public License v3.0, and you may redistribute it under the same licence.")
                        Text("Dynamic, on-device silence generation draws on the approach from ios-calltone-silence: it reads this device's original tone and makes a matching silent one.")
                        if let url = URL(string: referenceURL) {
                            Link("ios-calltone-silence reference", destination: url)
                        }
                        Text("Siri phrases, AppIntents, the tonezero URL scheme and the pairing-code notification are adapted from AirliftSilence-iOS (MIT).")
                        if let url = URL(string: automationReferenceURL) {
                            Link("AirliftSilence-iOS reference", destination: url)
                        }
                        if let url = URL(string: automationLicenseURL) {
                            Link("AirliftSilence-iOS MIT license", destination: url)
                        }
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
            .onAppear { exportedLogURL = ToneZeroLog.shared.exportFile() }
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
                ToneZeroAdvancedSettingsView()
            }
            .sheet(isPresented: $showingAirliftSetup) {
                ToneZeroAirliftSetupView()
            }
            .sheet(isPresented: $showingBackupFiles) {
                ToneZeroBackupView()
            }
            .sheet(isPresented: $showingOnboarding) {
                ToneZeroOnboardingView()
            }
            .sheet(isPresented: $showingLog) {
                ToneZeroLogView()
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
    ToneZeroAboutView()
}
