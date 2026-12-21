import Foundation
import UserNotifications

extension Notification.Name {
    /// Posted inside the app when the user taps the "finish your transfer" notification.
    static let redirectOpenIntercept = Notification.Name("redirectOpenIntercept")
}

/// The shield can't open the app directly, so the shield action posts a local
/// notification; tapping it opens the app on the intercept screen.
enum RedirectNotifications {
    static let finishTransferIdentifier = "finish-transfer"

    @discardableResult
    static func requestPermission() async -> Bool {
        (try? await UNUserNotificationCenter.current()
            .requestAuthorization(options: [.alert, .sound])) ?? false
    }

    static func scheduleFinishTransfer() {
        let content = UNMutableNotificationContent()
        content.title = "Turn that bet into savings"
        content.body = "Tap to choose an amount and send it to your emergency fund."
        content.sound = .default

        // A nil trigger delivers the notification right away.
        let request = UNNotificationRequest(
            identifier: finishTransferIdentifier,
            content: content,
            trigger: nil
        )
        UNUserNotificationCenter.current().add(request)
    }
}
