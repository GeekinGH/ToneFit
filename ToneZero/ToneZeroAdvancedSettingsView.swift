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

                Section {
                    if interfaces.isEmpty {
                        Text("No interfaces reported.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(NetworkStatus.keyInterfaces(in: interfaces)) { iface in
                            interfaceRow(iface, labelled: true)
                        }
                        let others = NetworkStatus.otherInterfaces(in: interfaces)
                        if !others.isEmpty {
                            DisclosureGroup {
                                ForEach(others) { iface in
                                    interfaceRow(iface, labelled: false)
                                }
                            } label: {
                                Text(verbatim: String(
                                    format: String(localized: "Show all %d interfaces"),
                                    others.count
                                ))
                            }
                        }
                    }
                } header: {
                    Text("Network Interfaces")
                } footer: {
                    Text("Only the interfaces that carry traffic are listed. The rest belong to iOS — loopback, AirDrop, AirPlay, IPsec side channels, spare SIM planes — and say nothing about whether ToneZero can reach the device, so they stay folded away.")
                        .font(.footnote)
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
                validate()
            }
        }
    }

    /// A name, an optional role and an address. Only the tunnel that is
    /// actually carrying traffic gets a label: tagging every `utun*` and
    /// `ipsec*` row "Tunnel" made five helpers look like five candidates.
    private func interfaceRow(_ iface: NetworkStatus.Interface, labelled: Bool) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: iface.name)
                    .font(.footnote.weight(.medium))
                if labelled, let role = interfaceRole(iface) {
                    Text(verbatim: role)
                        .font(.caption2)
                        .foregroundStyle(.orange)
                }
            }
            Spacer(minLength: 8)
            // Wi-Fi on an IPv6-only network has no IPv4 address, so show
            // whichever family exists.
            Text(verbatim: iface.ipv4 ?? iface.ipv6 ?? "—")
                .font(.footnote.monospaced())
                .foregroundStyle(iface.isUp && iface.isRunning ? .primary : .secondary)
        }
    }

    private func interfaceRole(_ iface: NetworkStatus.Interface) -> String? {
        if iface.name == "en0" { return String(localized: "Wi-Fi") }
        if iface.name.hasPrefix("pdp_ip") { return String(localized: "Cellular") }
        if iface.name == NetworkStatus.activeTunnel(in: interfaces)?.name {
            return String(localized: "Tunnel · in use")
        }
        return nil
    }

    private func validate() {
        validationError = TargetHostConfig.validate(customHost)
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
