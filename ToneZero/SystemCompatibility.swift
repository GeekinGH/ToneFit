import Foundation
import UIKit

/// How well this iOS release has been verified against the AirTraffic sandbox
/// escape ToneZero relies on.
///
/// A verdict is advisory, never a gate. A release we have not tested may still
/// expose the tone files; the only authoritative answer is an actual read.
/// The UI shows a warning and lets the user continue either way.
enum SystemSupport: Equatable {
    case supported
    case unverified
    case knownUnsupported
}

/// Supported system range follows the airlift AirTraffic sandbox escape:
/// iOS/iPadOS 18.0 through 27.2. Releases outside that range are *not*
/// blocked — they are flagged so the user can still try them.
enum SystemCompatibility {
    static var support: SystemSupport {
        let version = ProcessInfo.processInfo.operatingSystemVersion
        if version.majorVersion < 18 { return .knownUnsupported }
        if version.majorVersion > 27 { return .unverified }
        if version.majorVersion == 27 {
            if version.minorVersion > 2 { return .unverified }
            if version.minorVersion == 2, version.patchVersion > 0 { return .unverified }
        }
        return .supported
    }

    /// Boolean convenience for callers that only need a quick answer. No
    /// operation is refused on the strength of this value.
    static var isSupported: Bool { support == .supported }

    /// On-device pairing (Settings › Developer Mode › Pair with ToneZero) is
    /// only offered on iOS 27 and later. Below that the pairing file has to be
    /// generated on a computer (iloader or idevice_pair) and imported.
    static var supportsOnDevicePairing: Bool {
        ProcessInfo.processInfo.operatingSystemVersion.majorVersion >= 27
    }

    /// e.g. "iOS 27.2.1". Used in the warning card and the Settings row.
    static var currentVersionDescription: String {
        let version = ProcessInfo.processInfo.operatingSystemVersion
        let platform = UIDevice.current.userInterfaceIdiom == .pad ? "iPadOS" : "iOS"
        return "\(platform) \(version.majorVersion).\(version.minorVersion).\(version.patchVersion)"
    }

    static var supportedRangeDescription: String {
        String(localized: "iOS/iPadOS 18.0–27.2 B2")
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
        }
    }
}
