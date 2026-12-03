import SwiftUI

/// Loopback connection settings.
///
/// The main audience is users whose LocalDevVPN device IP differs from the
/// build-time default (see issues #5/#7/#8 — connection refused on
/// 172.16.0.1 / 10.7.0.1). Here they can see the live interface state and set a
/// custom device IP that is dialed before any tone operation.
struct ToneZeroAdvancedSettingsView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var customHost: String = TargetHostConfig.custom ?? ""
    @State private var validationError: String?
    @State private var savedNotice: String?
    @State private var interfaces: [NetworkStatus.Interface] = []
    /// Snapshot taken on appear and after a clear, so the row does not read the
    /// manifest on every redraw and still updates the moment the cache changes.
    @State private var cacheSummary: SilenceCacheSummary = .missing

    var body: some View {
        NavigationStack {
            List {
                Section {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Custom Device IP")
                            .font(.headline)
                        // Interpolated into String(format:) rather than Text
                        // interpolation: a SwiftUI-interpolated key would never
                        // match the "%@" catalog entry and would ship untranslated.
                        Text(String(format: String(localized: "The loopback connection dials this address. Leave it blank to use the built-in default (%@). Set it only if your LocalDevVPN uses a different device IP."), TargetHostConfig.buildDefault))
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }

                    TextField("10.7.0.1", text: $customHost)
                        .keyboardType(.numbersAndPunctuation)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .font(.body.monospaced())
                        .onChange(of: customHost) {
                            savedNotice = nil
                            validate()
                        }

                    if let validationError {
                        Label(validationError, systemImage: "exclamationmark.triangle.fill")
                            .font(.footnote)
                            .foregroundStyle(.red)
                    }

                    HStack(spacing: 12) {
                        Button("Save") { save() }
                            .buttonStyle(.borderedProminent)
                            // Nothing to save while the input is empty and no
                            // override is active, or while it does not validate.
                            .disabled(validationError != nil || (customHost.isEmpty && !TargetHostConfig.isCustomized))
                        if TargetHostConfig.isCustomized {
                            Button("Reset to Default", role: .destructive) { reset() }
                                .buttonStyle(.bordered)
                        }
                    }

                    if let savedNotice {
                        Label(savedNotice, systemImage: "checkmark.circle.fill")
                            .font(.footnote)
                            .foregroundStyle(.green)
                    }
                }

                Section("Current Connection") {
                    LabeledContent("Target", value: TargetHostConfig.effective)
                    LabeledContent("Wi-Fi", value: NetworkStatus.wifiActive
                        ? String(localized: "Connected")
                        : String(localized: "Not connected"))
                    LabeledContent(
                        "Tunnel",
                        value: NetworkStatus.tunnelInterfaceAddress ?? String(localized: "Not connected")
                    )
                }

                Section("Network Interfaces") {
                    if interfaces.isEmpty {
                        Text("No interfaces reported.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(Array(interfaces.enumerated()), id: \.offset) { _, iface in
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(verbatim: iface.name)
                                        .font(.footnote.weight(.medium))
                                    if NetworkStatus.isTunnelInterface(iface.name) {
                                        Text("Tunnel")
                                            .font(.caption2)
                                            .foregroundStyle(.orange)
                                    }
                                }
                                Spacer(minLength: 8)
                                // Wi-Fi on an IPv6-only network has no IPv4
                                // address, so show whichever family exists.
                                Text(verbatim: iface.ipv4 ?? iface.ipv6 ?? "—")
                                    .font(.footnote.monospaced())
                                    .foregroundStyle(iface.isUp && iface.isRunning ? .primary : .secondary)
                            }
                        }
                    }
                }
                Section("Silence Cache") {
                    LabeledContent("State", value: Self.describe(cacheSummary))
                    if case .ready(let files, let createdAt) = cacheSummary {
                        LabeledContent("Files", value: "\(files)")
                        LabeledContent("Cached", value: ToneZeroStamp.short(createdAt))
                    }
                    // Shown verbatim: this is a path to quote in a bug report,
                    // not something the app wants you to browse.
                    Text(verbatim: SilenceCache.directoryPath)
                        .font(.caption2.monospaced())
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                    Text("The bytes that made this device silent, kept so a locked-screen run can write them in one step instead of reading all three tones back. It lives in Application Support, not next to your backups, because it is rebuilt data rather than a copy of the originals.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    Button("Forget Cached Silence", role: .destructive) {
                        SilenceCache.clear()
                        cacheSummary = SilenceCache.summary()
                        savedNotice = String(localized: "Silence cache forgotten")
                    }
                    Text("The next run reads the tones again and rebuilds the cache. Until then a locked-screen run has nothing to write and will refuse.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            .navigationTitle("Loopback Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .onAppear {
                customHost = TargetHostConfig.custom ?? ""
                interfaces = NetworkStatus.interfaces()
                cacheSummary = SilenceCache.summary()
                validate()
            }
        }
    }

    private func validate() {
        validationError = TargetHostConfig.validate(customHost)
    }

    /// One phrase for the cache state. Kept out of `body` so the same wording
    /// is used by the row and by the confirmation after clearing.
    private static func describe(_ summary: SilenceCacheSummary) -> String {
        switch summary {
        case .ready(let files, _):
            return String(format: String(localized: "Ready · %d files"), files)
        case .missing:
            return String(localized: "Not built yet")
        case .stale(let reason):
            return String(format: String(localized: "Unusable · %@"), reason)
        }
    }

    private func save() {
        validate()
        guard validationError == nil else { return }
        let trimmed = customHost.trimmingCharacters(in: .whitespacesAndNewlines)
        TargetHostConfig.custom = trimmed.isEmpty ? nil : trimmed
        ToneZeroLog.shared.append("loopback: custom target host set to '\(TargetHostConfig.effective)'")
        // Apply immediately so the next tone operation uses it without a relaunch.
        NetworkStatus.syncTargetHostsToAirlift()
        interfaces = NetworkStatus.interfaces()
        savedNotice = String(localized: "Saved")
    }

    private func reset() {
        TargetHostConfig.custom = nil
        customHost = ""
        validationError = nil
        ToneZeroLog.shared.append("loopback: custom target host cleared, using '\(TargetHostConfig.buildDefault)'")
        NetworkStatus.syncTargetHostsToAirlift()
        savedNotice = String(localized: "Reset to default")
    }
}

#Preview {
    ToneZeroAdvancedSettingsView()
}
