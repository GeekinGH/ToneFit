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

// MARK: - Action parameter

/// Makes the action a pickable menu in Shortcuts instead of a typed string.
/// `nonisolated` is required because this project defaults to MainActor
/// isolation, while AppIntents requires a non-isolated conformance for its
/// `Sendable` requirements. `CaseIterable.allCases` is synthesised in the
/// enum's own file (see `CallRecordingToneService.swift`).
extension ToneZeroIntentAction: nonisolated AppEnum {
    public static var typeDisplayRepresentation: TypeDisplayRepresentation {
        TypeDisplayRepresentation(
            name: LocalizedStringResource("Intent action")
        )
    }

    public static var caseDisplayRepresentations: [ToneZeroIntentAction: DisplayRepresentation] {
        [
            .check: DisplayRepresentation(title: "Check"),
            .silence: DisplayRepresentation(title: "Silence"),
            .restore: DisplayRepresentation(title: "Restore"),
        ]
    }
}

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

/// One action with a menu, so a Shortcut can pick check / silence / restore
/// per run and the app's actions appear in the Shortcuts app.
struct ToneZeroAnnouncementIntent: AppIntent {

    static var title: LocalizedStringResource { "Recording announcement" }

    static var description: IntentDescription? {
        IntentDescription(
            "Checks, silences or restores the call-recording announcement. Needs the loopback tunnel connected and a pairing file imported."
        )
    }

    /// A run is a tens-of-seconds device session. A background intent gets
    /// killed after a few seconds and tears the tunnel down mid-transfer, so
    /// the app must come to the foreground. (`openAppWhenRun` is deprecated in
    /// iOS 26 in favour of `supportedModes`, which the iOS 18 floor lacks.)
    static var openAppWhenRun: Bool { true }

    @Parameter(title: "Action", default: .check)
    var action: ToneZeroIntentAction

    static var parameterSummary: some ParameterSummary {
        Summary("\(\.$action) for call recording")
    }

    func perform() async throws -> some IntentResult & ProvidesDialog & ReturnsValue<String> {
        let outcome = await IntentRunner.run(action)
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
            intent: ToneZeroAnnouncementIntent(),
            phrases: [
                "\(.applicationName) 检查录音提示音",
                "Check the call-recording announcement in \(.applicationName)",
            ],
            shortTitle: "Recording announcement",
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
