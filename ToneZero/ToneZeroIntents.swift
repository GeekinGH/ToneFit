//
//  ToneZeroIntents.swift
//  ToneZero
//
//  Siri, Shortcuts and Spotlight entry points for the three device actions.
//  Adapted from AirliftSilence-iOS (`SilenceIntents.swift`, MIT; full notice in
//  `Vendor/AirliftSilence-iOS/LICENSE`) for ToneZero's dynamic silence
//  generation and serialized service queue.
//

import AppIntents
import Foundation

// MARK: - Shared runner

/// Every intent goes through the service's queue rather than the engine, so a
/// Shortcut and a screen tap share one chain — the device only tolerates one
/// tone session at a time.
private enum IntentRunner {
    static func run(_ action: ToneZeroIntentAction) async -> ToneZeroIntentOutcome {
        await CallRecordingToneService.shared.runIntentAction(action)
    }
}

// MARK: - Intents

/// A run is a tens-of-seconds device session. A background intent gets killed
/// after a few seconds and tears the tunnel down mid-transfer, so the app must
/// come to the foreground. (`openAppWhenRun` is deprecated in iOS 26 in favour
/// of `supportedModes`, which the iOS 18 floor lacks.) All three intents below
/// share that requirement.
///
/// Each action gets its own intent instead of one intent with an action menu:
/// Shortcuts and Siri list intents by title, and a menu intent can only be
/// titled with a noun, which read as "Recording announcement" and looked like a
/// status item next to the two verb-shaped ones.
struct ToneZeroCheckIntent: AppIntent {

    static var title: LocalizedStringResource { "Check call-recording announcement" }

    static var description: IntentDescription? {
        IntentDescription(
            "Reads the call-recording tones back and reports whether they are silent. Needs the loopback tunnel connected and a pairing file imported."
        )
    }

    static var openAppWhenRun: Bool { true }

    func perform() async throws -> some IntentResult & ProvidesDialog & ReturnsValue<String> {
        let outcome = await IntentRunner.run(.check)
        return .result(value: outcome.summary, dialog: "\(outcome.summary)")
    }
}

/// One-tap silencing, with no parameter menu to walk through. This is the
/// action a charging / scheduled automation should call.
struct ToneZeroSilenceIntent: AppIntent {

    static var title: LocalizedStringResource { "Silence call-recording announcement" }

    static var description: IntentDescription? {
        IntentDescription("Generates a silent copy of each recording tone from the original and writes it to the device.")
    }

    static var openAppWhenRun: Bool { true }

    func perform() async throws -> some IntentResult & ProvidesDialog & ReturnsValue<String> {
        let outcome = await IntentRunner.run(.silence)
        return .result(value: outcome.summary, dialog: "\(outcome.summary)")
    }
}

/// Puts the user's saved originals back. Restore rules still apply: with no
/// backup the app reports that the originals are already in place.
struct ToneZeroRestoreIntent: AppIntent {

    static var title: LocalizedStringResource { "Restore call-recording announcement" }

    static var description: IntentDescription? {
        IntentDescription("Restores the original recording tones from the app's backup.")
    }

    static var openAppWhenRun: Bool { true }

    func perform() async throws -> some IntentResult & ProvidesDialog & ReturnsValue<String> {
        let outcome = await IntentRunner.run(.restore)
        return .result(value: outcome.summary, dialog: "\(outcome.summary)")
    }
}

// MARK: - Siri / Spotlight phrases

/// Registers the actions in Shortcuts and Spotlight without the user adding
/// them first. Every phrase contains `\(.applicationName)`; AppIntents requires
/// that token, and it resolves to the app's localized display name.
struct ToneZeroShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: ToneZeroCheckIntent(),
            phrases: [
                "\(.applicationName) 检查录音提示音",
                "Check the call-recording announcement in \(.applicationName)",
            ],
            shortTitle: "Check announcement",
            systemImageName: "waveform.badge.magnifyingglass"
        )
        AppShortcut(
            intent: ToneZeroSilenceIntent(),
            phrases: [
                "\(.applicationName) 去掉录音提示音",
                "Silence the call-recording announcement in \(.applicationName)",
            ],
            shortTitle: "Silence announcement",
            systemImageName: "speaker.slash.fill"
        )
        AppShortcut(
            intent: ToneZeroRestoreIntent(),
            phrases: [
                "\(.applicationName) 恢复录音提示音",
                "Restore the call-recording announcement in \(.applicationName)",
            ],
            shortTitle: "Restore announcement",
            systemImageName: "arrow.uturn.backward"
        )
    }
}
