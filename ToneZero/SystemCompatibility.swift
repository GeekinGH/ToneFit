import Darwin
import Foundation
import UIKit

/// How well this iOS release has been verified against the AirTraffic sandbox
/// escape ToneZero relies on.
///
/// A verdict is normally advisory: a release we have not tested may still
/// expose the tone files, and only an actual read settles it. `.patched` is the
/// one exception — see its own note.
enum SystemSupport: Equatable {
    case supported
    case unverified
    case knownUnsupported
    /// Apple closed the AirTraffic file boundary in iOS 27.2. Writes that
    /// resolve outside Media are silently skipped, symlink staging is rejected,
    /// and a new symlink cannot be created through AFC either. Nothing can be
    /// written back — including the restore step of a read — so this is the one
    /// verdict that refuses an operation instead of warning about it.
    case patched
}

/// Supported system range follows the airlift AirTraffic sandbox escape:
/// iOS/iPadOS 18.0 through 27.1. From 27.2 the escape is closed.
enum SystemCompatibility {
    static var support: SystemSupport {
        let version = ProcessInfo.processInfo.operatingSystemVersion
        if version.majorVersion < 18 { return .knownUnsupported }
        if version.majorVersion > 27 { return .patched }
        if version.majorVersion == 27, version.minorVersion >= 2 { return .patched }
        return .supported
    }

    /// Boolean convenience for callers that only need a quick answer. No
    /// operation is refused on the strength of this value — `blocksOperations`
    /// is the one that refuses.
    static var isSupported: Bool { support == .supported }

    /// Whether every device operation has to be refused. Version is the only
    /// signal available: 27.2 beta 3, 27.2 final and 27.2.1 all report 27.2.0
    /// to `ProcessInfo`, and all three are closed.
    static var blocksOperations: Bool { support == .patched }

    /// On-device pairing (Settings › Developer Mode › Pair with ToneZero) is
    /// only offered on iOS 27 and later. Below that the pairing file has to be
    /// generated on a computer (iloader or idevice_pair) and imported.
    static var supportsOnDevicePairing: Bool {
        ProcessInfo.processInfo.operatingSystemVersion.majorVersion >= 27
    }

    /// The OS build string, e.g. "24B119". Two releases inside one
    /// major.minor are indistinguishable by version number — 27.2 beta 2 works
    /// and 27.2 beta 3 does not — so the build is the only field that can
    /// separate them in a bug report.
    static var currentBuild: String? {
        var size = 0
        guard sysctlbyname("kern.osversion", nil, &size, nil, 0) == 0, size > 0 else {
            return nil
        }
        var buffer = [CChar](repeating: 0, count: size)
        guard sysctlbyname("kern.osversion", &buffer, &size, nil, 0) == 0 else {
            return nil
        }
        let build = String(cString: buffer).trimmingCharacters(in: .whitespacesAndNewlines)
        return build.isEmpty ? nil : build
    }

    /// e.g. "iOS 27.2 (24B119)". Used in the warning card, Settings and the log.
    /// The build is part of it because it is the only way to tell two releases
    /// of the same version apart.
    static var currentVersionDescription: String {
        let version = ProcessInfo.processInfo.operatingSystemVersion
        let platform = UIDevice.current.userInterfaceIdiom == .pad ? "iPadOS" : "iOS"
        let number = "\(version.majorVersion).\(version.minorVersion).\(version.patchVersion)"
        guard let build = currentBuild else { return "\(platform) \(number)" }
        return "\(platform) \(number) (\(build))"
    }

    static var supportedRangeDescription: String {
        String(localized: "iOS/iPadOS 18.0–27.1")
    }

    /// Short status line shown in Settings next to the current version.
    static var supportDescription: String {
        switch support {
        case .supported:
            return String(localized: "Verified range — supported.")
        case .unverified:
            return String(localized: "Not yet verified — you can still try; the actual read decides.")
        case .knownUnsupported:
            return String(localized: "Outside the supported range — unlikely to work, but you can still try.")
        case .patched:
            return String(localized: "Apple closed this channel in iOS 27.2, so the tone files cannot be read or written here.")
        }
    }
}
