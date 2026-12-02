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

    /// A Shortcut can only read one value out of an action, so the status and
    /// the detail travel in the same string on separate lines: the notification
    /// shows both at once, and `Split Text` by newline hands the Shortcut a
    /// status it can branch on. The dialog carries the detail only — Siri should
    /// not read a status header out loud.
    ///
    /// A failure is reported as a value rather than thrown: the automation that
    /// calls this usually posts a notification afterwards, and a thrown error
    /// would stop the Shortcut before that notification is sent.
    /// `nonisolated` because `AppIntent.perform()` is non-isolated: under the
    /// project's `SWIFT_DEFAULT_ACTOR_ISOLATION = MainActor` a plain static
    /// would be main-actor bound and every call site would need `await`.
    nonisolated static func report(_ outcome: ToneZeroIntentOutcome) -> (value: String, dialog: String) {
        let status = outcome.ok
            ? String(localized: "Success")
            : String(localized: "Failed")
        return ("\(status)\n\(outcome.summary)", outcome.summary)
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
        let report = IntentRunner.report(await IntentRunner.run(.check))
        return .result(value: report.value, dialog: "\(report.dialog)")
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
        let report = IntentRunner.report(await IntentRunner.run(.silence))
        return .result(value: report.value, dialog: "\(report.dialog)")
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
        let report = IntentRunner.report(await IntentRunner.run(.restore))
        return .result(value: report.value, dialog: "\(report.dialog)")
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
