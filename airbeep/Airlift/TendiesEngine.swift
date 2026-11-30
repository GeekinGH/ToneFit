//
//  TendiesEngine.swift
//  AirCard-iOS
//
//  Minimal Airlift bridge: device container lookup and respring, used for
//  pairing/VPN connectivity checks. Wallpaper-specific logic was removed.
//

import Foundation
import AirliftFFI

public final class TendiesEngine {
    public static let shared = TendiesEngine()

    private init() {}

    // MARK: - Auto-detect PosterBoard Container

    public func detectPosterBoardContainer(pairingPath: String) async throws -> String {
        try await Self.findContainer(pairingPath: pairingPath)
    }

    /// Static so the detached probe task never has to capture `self`: the
    /// engine is a plain class, not Sendable, and Swift 6 concurrency checks
    /// reject capturing it across a task boundary.
    private static func findContainer(pairingPath: String) async throws -> String {
        return try await withCheckedThrowingContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                var outContainer: UnsafeMutablePointer<CChar>? = nil
                var outError: UnsafeMutablePointer<CChar>? = nil

                let rc = pairingPath.withCString { pairC in
                    "com.apple.PosterBoard".withCString { bundleC in
                        al_find_app_container(pairC, bundleC, nil, nil, &outContainer, &outError)
                    }
                }

                if rc == 0, let p = outContainer {
                    let containerStr = String(cString: p)
                    al_string_free(p)
                    continuation.resume(returning: containerStr)
                } else {
                    let errStr = outError.flatMap { p in
                        let s = String(cString: p)
                        al_string_free(p)
                        return s
                    } ?? "Failed to find PosterBoard container"
                    continuation.resume(throwing: NSError(
                        domain: "TendiesEngine",
                        code: Int(rc),
                        userInfo: [NSLocalizedDescriptionKey: errStr]
                    ))
                }
            }
        }
    }

    /// A real tunnel round trip with a hard deadline. Used before any tone
    /// operation so a half-dead VPN fails in `timeout` seconds instead of
    /// stalling in the Rust core's 5s × 24 read retries.
    ///
    /// The FFI call itself cannot be cancelled — it runs on a GCD queue and
    /// resumes a continuation whenever it gets round to it. The timeout is a
    /// separate detached task and the first result wins. Losing tasks keep
    /// running in the background but can no longer block the caller, which is
    /// the intended behaviour here.
    public func probeReachable(pairingPath: String, timeout: TimeInterval = 3) async -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        return await withCheckedContinuation { (continuation: CheckedContinuation<Bool, Never>) in
            let once = ProbeResultOnce()
            Task.detached {
                do {
                    _ = try await Self.findContainer(pairingPath: pairingPath)
                    once.finish { continuation.resume(returning: true) }
                } catch {
                    once.finish { continuation.resume(returning: false) }
                }
            }
            Task.detached {
                let remaining = max(0, deadline.timeIntervalSinceNow)
                try? await Task.sleep(nanoseconds: UInt64(remaining * 1_000_000_000))
                once.finish { continuation.resume(returning: false) }
            }
        }
    }
}

/// Guarantees a continuation is resumed exactly once when a probe and its
/// timeout race each other. A plain `Bool` is not enough: both tasks run off
/// the main actor, so the flag needs a lock.
private final class ProbeResultOnce: @unchecked Sendable {
    private let lock = NSLock()
    private var finished = false

    func finish(_ action: () -> Void) {
        lock.lock()
        defer { lock.unlock() }
        guard !finished else { return }
        finished = true
        action()
    }
}

extension TendiesEngine {
    // MARK: - Send Respring Signal via Tunnel

    public func sendRespringSignal(pairingPath: String) async -> Bool {
        return await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                var outError: UnsafeMutablePointer<CChar>? = nil
                let rc = pairingPath.withCString { pC in
                    al_device_respring(pC, nil, nil, &outError)
                }
                if let p = outError {
                    al_string_free(p)
                }
                continuation.resume(returning: rc == 0)
            }
        }
    }
}
