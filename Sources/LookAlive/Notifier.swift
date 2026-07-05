import Foundation
import UserNotifications
import AppKit

/// Posts local notifications, degrading gracefully when the process has no bundle
/// identity (e.g. run as a bare binary), where UNUserNotificationCenter is unusable.
final class Notifier {
    private var available: Bool { Bundle.main.bundleIdentifier != nil }
    private let soundPlayer = SoundPlayer()

    /// Ask for notification permission up front. Safe no-op when unavailable.
    func requestAuthorization() {
        guard available else { return }
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }
    }

    /// Post an alert. Falls back to a system beep if notifications aren't available
    /// or fail to post.
    /// Post an alert banner and, if `soundName` is non-nil, play that sound directly
    /// (so it works even when notifications aren't authorized / are silenced).
    func notify(title: String, body: String, soundName: String?) {
        if let soundName { playSound(named: soundName) }

        guard available else { return }
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        // Sound is handled directly above; keep the banner silent to avoid doubling.
        let request = UNNotificationRequest(identifier: UUID().uuidString,
                                            content: content,
                                            trigger: nil)
        UNUserNotificationCenter.current().add(request) { _ in }
    }

    /// Play a synthesized alert preset or named system sound (beep fallback).
    func playSound(named name: String) {
        soundPlayer.play(named: name)
    }
}
