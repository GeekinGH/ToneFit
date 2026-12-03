import AirliftFFI
import Darwin
import Foundation

/// Local interface enumeration via `getifaddrs`.
///
/// Everything here is read from the interface table only — deterministic and
/// offline, with no route probes or test connections.
enum NetworkStatus {
    struct Interface: Identifiable {
        /// One entry per name: `interfaces()` merges the IPv4 and IPv6 rows
        /// that `getifaddrs` reports for the same interface.
        var id: String { name }
        let name: String
        /// Present only when the interface has an IPv4 address. Wi-Fi on an
        /// IPv6-only network has none, which is why presence must not be
        /// inferred from this alone.
        let ipv4: String?
        let ipv6: String?
        let isUp: Bool
        let isRunning: Bool
    }

    /// All IPv4 and IPv6 interfaces, in system order, merged by name.
    ///
    /// IPv6 is collected for presence checks only: an IPv6-only Wi-Fi network
    /// still has `en0` up, but it carries no IPv4 address, so a table that
    /// only enumerated `AF_INET` reported "no Wi-Fi" on those networks.
    static func interfaces() -> [Interface] {
        var byName: [String: (ipv4: String?, ipv6: String?, up: Bool, running: Bool)] = [:]
        var order: [String] = []
        var ifaddr: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifaddr) == 0, let first = ifaddr else { return [] }
        defer { freeifaddrs(ifaddr) }

        var cursor: UnsafeMutablePointer<ifaddrs>? = first
        while let current = cursor {
            defer { cursor = current.pointee.ifa_next }
            guard let addr = current.pointee.ifa_addr else { continue }
            let family = addr.pointee.sa_family
            guard family == sa_family_t(AF_INET) || family == sa_family_t(AF_INET6) else { continue }
            guard let host = numericHost(addr) else { continue }

            let flags = current.pointee.ifa_flags
            let name = String(cString: current.pointee.ifa_name)
            var entry = byName[name]
                ?? (ipv4: String?.none, ipv6: String?.none, up: false, running: false)
            if family == sa_family_t(AF_INET) {
                entry.ipv4 = host
            } else {
                entry.ipv6 = host
            }
            entry.up = flags & UInt32(IFF_UP) != 0
            entry.running = flags & UInt32(IFF_RUNNING) != 0
            if byName[name] == nil { order.append(name) }
            byName[name] = entry
        }

        return order.compactMap { name in
            guard let entry = byName[name] else { return nil }
            return Interface(
                name: name,
                ipv4: entry.ipv4,
                ipv6: entry.ipv6,
                isUp: entry.up,
                isRunning: entry.running
            )
        }
    }

    private static func numericHost(_ addr: UnsafeMutablePointer<sockaddr>) -> String? {
        var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
        let length = socklen_t(addr.pointee.sa_len)
        guard getnameinfo(addr, length, &host, socklen_t(host.count), nil, 0, NI_NUMERICHOST) == 0 else {
            return nil
        }
        return String(cString: host)
    }

    /// A link-local IPv6 address (`fe80::/10`) exists even on an interface that
    /// has not associated with a network, so it proves nothing on its own.
    private static func isUsableIPv6(_ host: String?) -> Bool {
        guard let host else { return false }
        return !host.lowercased().hasPrefix("fe80")
    }

    static func isTunnelInterface(_ name: String) -> Bool {
        name.hasPrefix("utun") || name.hasPrefix("ipsec")
            || name.hasPrefix("tap") || name.hasPrefix("ppp")
    }

    /// The tunnel that is actually carrying traffic, out of the several the
    /// system keeps around. An IPv4 address is the test, not the number: iOS
    /// holds `utun0`…`utun4` open as helpers carrying only link-local IPv6,
    /// while the LocalDevVPN tunnel is whichever one owns an IPv4 address.
    static func activeTunnel(in all: [Interface]) -> Interface? {
        all.first { isTunnelInterface($0.name) && $0.isUp && $0.ipv4 != nil }
    }

    /// The rows worth showing without expanding anything: Wi-Fi, the tunnel in
    /// use and the cellular data plane. The rest of the table is iOS plumbing —
    /// `lo0`, AirDrop (`awdl0`), AirPlay (`llw0`), IPsec side channels, the
    /// extra SIM planes — and a screen that lists all of it reads as broken
    /// rather than as information.
    static func keyInterfaces(in all: [Interface]) -> [Interface] {
        var result: [Interface] = []
        if let wifi = all.first(where: { $0.name == "en0" }) {
            result.append(wifi)
        }
        if let tunnel = activeTunnel(in: all) {
            result.append(tunnel)
        }
        if let cellular = all.first(where: { $0.name.hasPrefix("pdp_ip") && $0.ipv4 != nil }) {
            result.append(cellular)
        }
        return result
    }

    /// Everything the key list leaves out, for the folded-away section.
    static func otherInterfaces(in all: [Interface]) -> [Interface] {
        let shown = Set(keyInterfaces(in: all).map(\.name))
        return all.filter { !shown.contains($0.name) }
    }

    /// Wi-Fi is carrying traffic. `en0` is Wi-Fi on both iPhone and iPad
    /// (cellular shows up as `pdp_ip*`).
    ///
    /// `IFF_RUNNING` is deliberately not required: it is not set for a short
    /// window right after association, and requiring it made a just-connected
    /// network look absent. An assigned address is the stronger signal, and it
    /// may be IPv6-only.
    static var wifiActive: Bool {
        interfaces().contains { iface in
            iface.name == "en0" && iface.isUp
                && (iface.ipv4 != nil || isUsableIPv6(iface.ipv6))
        }
    }

    /// A loopback VPN tunnel is up (LocalDevVPN, SideStore WireGuard, …).
    ///
    /// An IPv4 address is required on purpose: the system's own `utun*` helpers
    /// usually carry only link-local IPv6, so this keeps them from being
    /// mistaken for the tunnel without relying on interface numbering.
    static var loopbackTunnelActive: Bool {
        interfaces().contains { iface in
            isTunnelInterface(iface.name) && iface.isUp && iface.ipv4 != nil
        }
    }

    /// The tunnel's own address, for the runtime log and setup screen. This
    /// is *not* a dial target — in a loopback VPN the device RSD endpoint is
    /// the peer address, typically the tunnel address with the last octet
    /// decremented.
    static var tunnelInterfaceAddress: String? {
        activeTunnel(in: interfaces())?.ipv4
    }

    /// Extra candidate hosts for the Rust core. Tunnel interfaces are excluded
    /// on purpose: dialing our own tunnel address reaches the wrong end of a
    /// loopback VPN. Non-tunnel addresses cover the case where the tunnel
    /// listener yields a port but no host. Wi-Fi first.
    static func tunnelHostCandidates() -> [String] {
        let usable = interfaces().filter {
            guard let ipv4 = $0.ipv4 else { return false }
            return !isTunnelInterface($0.name) && !ipv4.hasPrefix("127.")
                && $0.isUp && $0.isRunning
        }
        var result: [String] = []
        for iface in usable where iface.name == "en0" {
            if let ip = iface.ipv4, !result.contains(ip) { result.append(ip) }
        }
        for iface in usable where iface.name != "en0" {
            if let ip = iface.ipv4, !result.contains(ip) { result.append(ip) }
        }
        return result
    }

    /// Push the configured host plus runtime interface candidates into the
    /// Rust core, so tunnel dials adapt to the current network configuration.
    /// The configured host stays primary; the Rust side appends its own
    /// built-in LocalDevVPN fallbacks after our candidates.
    static func syncTargetHostsToAirlift() {
        // The user's Loopback Settings override wins over the build-time value.
        let configured = TargetHostConfig.effective
        let isCustom = TargetHostConfig.isCustomized
        if !configured.isEmpty {
            _ = configured.withCString { al_set_target_host($0) }
        }

        var candidates = tunnelHostCandidates()
        if !configured.isEmpty && !candidates.contains(configured) {
            candidates.insert(configured, at: 0)
        }
        ToneZeroLog.shared.append(
            "network: target=\(configured)\(isCustom ? " (custom)" : "") "
                + "candidates=\(candidates.isEmpty ? "none" : candidates.joined(separator: ",")) "
                + "wifi=\(wifiActive) tunnel=\(tunnelInterfaceAddress ?? "down")"
        )

        // al_set_target_hosts copies the strings; strdup keeps them alive for
        // the duration of the call and free() releases them right after.
        let cStrings = candidates.map { strdup($0) }
        defer { cStrings.forEach { free($0) } }
        let pointers = cStrings.map { UnsafePointer($0) }
        pointers.withUnsafeBufferPointer { buffer in
            if let base = buffer.baseAddress {
                _ = al_set_target_hosts(base, buffer.count)
            }
        }
    }
}
