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

/// Check and restore are foreground actions; silence has a background path.
///
/// A read is a move-and-restore: AirTraffic moves the tone out of its folder,
/// the bytes are read in Media, and the file is written back. If iOS suspends
/// the app in the middle of that, the file stays out — so anything that reads
/// must keep the app on screen, and `openAppWhenRun` is how that is expressed
/// on the iOS 18 floor (`supportedModes` replaces it on iOS 26).
///
/// Silence used to need the same treatment because a full run was seven device
/// round trips. With `SilenceCache` it can write the same-spec silence a
/// previous run already produced in a single write, without reading anything,
/// so it no longer needs the foreground — and a locked device, which refuses to
/// bring an app forward, can now run it.
///
/// Each action gets its own intent instead of one intent with an action menu:
/// Shortcuts and Siri list intents by title, and a menu intent can only be
/// titled with a noun, which read as "Recording announcement" and looked like a
/// status item next to the two verb-shaped ones.
struct ToneZeroCheckIntent: AppIntent {

    static var title: LocalizedStringResource { "Check announcement" }

    static var description: IntentDescription? {
        IntentDescription(
            "Reads the call-recording tones back and reports whether they are silent. Needs the loopback tunnel connected and a pairing file imported."
        )
    }

    static var openAppWhenRun: Bool { true }

    @available(iOS 26.0, *)
    static var supportedModes: IntentModes { .foreground }

    func perform() async throws -> some IntentResult & ProvidesDialog & ReturnsValue<String> {
        let report = IntentRunner.report(await IntentRunner.run(.check))
        return .result(value: report.value, dialog: "\(report.dialog)")
    }
}

/// One-tap silencing, with no parameter menu to walk through. This is the
/// action a charging / scheduled automation should call.
///
/// Runs in the background: with a valid cache it is one write and no read, so
/// it completes inside the background budget whether or not the screen is on.
/// Without a cache it refuses and says to open the app once — it never falls
/// back to the reading path behind the user's back.
struct ToneZeroSilenceIntent: AppIntent {

    static var title: LocalizedStringResource { "Silence announcement" }

    static var description: IntentDescription? {
        IntentDescription(
            "Writes the silent copy of each recording tone that a previous run generated for this device, in one write and without reading the originals. Requires one unlocked silence run first, and another after a system update."
        )
    }

    @available(iOS 26.0, *)
    static var supportedModes: IntentModes { .background }

    func perform() async throws -> some IntentResult & ProvidesDialog & ReturnsValue<String> {
        let report = IntentRunner.report(await IntentRunner.run(.silence))
        return .result(value: report.value, dialog: "\(report.dialog)")
    }
}

/// Puts the user's saved originals back. Restore rules still apply: with no
/// backup the app reports that the originals are already in place.
///
/// Stays in the foreground: deciding what to write needs a read of the current
/// tones, and the write itself is not the expensive part.
struct ToneZeroRestoreIntent: AppIntent {

    static var title: LocalizedStringResource { "Restore announcement" }

    static var description: IntentDescription? {
        IntentDescription("Restores the original recording tones from the app's backup.")
    }

    static var openAppWhenRun: Bool { true }

    @available(iOS 26.0, *)
    static var supportedModes: IntentModes { .foreground }

    func perform() async throws -> some IntentResult & ProvidesDialog & ReturnsValue<String> {
        let report = IntentRunner.report(await IntentRunner.run(.restore))
        return .result(value: report.value, dialog: "\(report.dialog)")
    }
}

// MARK: - Siri / Spotlight phrases

/// Registers the actions in Shortcuts and Spotlight without the user adding
/// them first. Every phrase contains `\(.applicationName)`; AppIntents requires
/// that token, and it resolves to the app's localized display name.
///
/// Two phrases per language on purpose. The first is the two-word form people
/// actually say — "ToneZero 静音" — and the second repeats it with the object
/// attached, so a mishear has somewhere to fall back to without going back to
/// the eight-word sentence this used to be. Siri matches on the whole phrase,
/// not on the app name alone, so the short form is not ambiguous with the
/// system's own mute command.
struct ToneZeroShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: ToneZeroCheckIntent(),
            phrases: [
                "\(.applicationName) 检查",
                "\(.applicationName) 检查提示音",
                "\(.applicationName) check",
                "\(.applicationName) check tones",
            ],
            shortTitle: "Check announcement",
            systemImageName: "waveform.badge.magnifyingglass"
        )
        AppShortcut(
            intent: ToneZeroSilenceIntent(),
            phrases: [
                "\(.applicationName) 静音",
                "\(.applicationName) 静音提示音",
                "\(.applicationName) mute",
                "\(.applicationName) mute tones",
            ],
            shortTitle: "Silence announcement",
            systemImageName: "speaker.slash.fill"
        )
        AppShortcut(
            intent: ToneZeroRestoreIntent(),
            phrases: [
                "\(.applicationName) 恢复",
                "\(.applicationName) 恢复提示音",
                "\(.applicationName) restore",
                "\(.applicationName) restore tones",
            ],
            shortTitle: "Restore announcement",
            systemImageName: "arrow.uturn.backward"
        )
    }
}
