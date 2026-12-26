import SwiftUI
import UserNotifications

@main
struct RedirectApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var model = AppModel()
    @StateObject private var screenTime = ScreenTimeManager()
    @StateObject private var vault = VaultModel()
    @StateObject private var account = AccountModel()
    @StateObject private var protect = ProtectModel()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(model)
                .environmentObject(screenTime)
                .environmentObject(vault)
                .environmentObject(account)
                .environmentObject(protect)
                .tint(Theme.accent)
                // The design is light; without this, dark-mode phones get white
                // text on Apple's controls over our light backgrounds.
                .preferredColorScheme(.light)
        }
    }
}

/// Routes notification taps (sent by the shield) into the app.
final class AppDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {

    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        UNUserNotificationCenter.current().delegate = self
        return true
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter,
                                didReceive response: UNNotificationResponse,
                                withCompletionHandler completionHandler: @escaping () -> Void) {
        if response.notification.request.identifier == RedirectNotifications.finishTransferIdentifier {
            SharedStore.shared.pendingIntercept = Date()
            NotificationCenter.default.post(name: .redirectOpenIntercept, object: nil)
        }
        completionHandler()
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter,
                                willPresent notification: UNNotification,
                                withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .sound])
    }
}
