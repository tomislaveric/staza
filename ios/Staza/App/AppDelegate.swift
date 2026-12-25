import UIKit
import UserNotifications

/// Receives what the system only tells the app delegate: the token of this phone and taps on notifications.
final class AppDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    private var container: AppContainer?
    /// A tap that started the app, until there is a container.
    private var pendingTap: [AnyHashable: Any]?

    /// The delegate has to be there before the launch ends; otherwise the tap that started the app is lost.
    func application(_ application: UIApplication, didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        UNUserNotificationCenter.current().delegate = self
        return true
    }

    func connect(_ container: AppContainer) {
        self.container = container
        guard let tap = pendingTap else { return }
        pendingTap = nil
        container.openNotification(userInfo: tap)
    }

    func opened(_ userInfo: [AnyHashable: Any]) {
        if let container { container.openNotification(userInfo: userInfo) } else { pendingTap = userInfo }
    }

    func application(_ application: UIApplication, didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data) {
        Task { await container?.push.received(token: deviceToken) }
    }

    func application(_ application: UIApplication, didFailToRegisterForRemoteNotificationsWithError error: Error) {
        container?.push.registrationFailed(error)
    }

    func userNotificationCenter(
        _ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse, withCompletionHandler completionHandler: @escaping () -> Void
    ) {
        if response.actionIdentifier == UNNotificationDefaultActionIdentifier { opened(response.notification.request.content.userInfo) }
        completionHandler()
    }

    /// In the foreground the card in My World says it, not a banner.
    func userNotificationCenter(
        _ center: UNUserNotificationCenter, willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        Task { await container?.loadNewActivities() }
        completionHandler([])
    }
}
