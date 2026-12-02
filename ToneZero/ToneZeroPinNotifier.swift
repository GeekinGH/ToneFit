//
//  ToneZeroPinNotifier.swift
//  ToneZero
//
//  Posts the pairing PIN as a local notification. Adapted from
//  AirliftSilence-iOS (`PinNotifier` in SilenceViewModel.swift, MIT; full notice
//  in `Vendor/AirliftSilence-iOS/LICENSE`): the user is inside Settings typing
//  the code, so the app's own screen is not visible.
//

import Foundation
import UserNotifications

enum ToneZeroPinNotifier {
    private static let identifier = "tonezero-pairing-pin"

    /// Ask once. A denied authorization simply means no notification — the PIN
    /// is still shown on the app screen and in the log, so pairing never
    /// depends on this.
    static func requestAuthorization() {
        UNUserNotificationCenter.current()
            .requestAuthorization(options: [.alert, .sound]) { _, _ in }
    }

    static func post(pin: String) {
        let content = UNMutableNotificationContent()
        content.title = String(
            format: String(localized: "Pairing code %@"), pin
        )
        content.body = String(
            localized: "Enter it in Settings › Privacy & Security › Developer Mode › Pair with ToneZero"
        )
        content.sound = .default
        content.interruptionLevel = .timeSensitive

        UNUserNotificationCenter.current().add(
            UNNotificationRequest(identifier: identifier, content: content, trigger: nil)
        )
    }

    static func clear() {
        let center = UNUserNotificationCenter.current()
        center.removeDeliveredNotifications(withIdentifiers: [identifier])
        center.removePendingNotificationRequests(withIdentifiers: [identifier])
    }
}
