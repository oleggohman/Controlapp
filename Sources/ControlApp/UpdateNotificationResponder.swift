import ControlAppKit
import UserNotifications

/// Opens the update when the user clicks the "ControlApp x.y.z is available" notification, and lets that
/// notification show while ControlApp is the active app. Other notifications keep the system's behaviour.
final class UpdateNotificationResponder: NSObject, UNUserNotificationCenterDelegate, Sendable {
    private let openUpdate: @MainActor @Sendable (String) -> Void

    /// `openUpdate` receives the clicked notification's category identifier, on the main actor.
    init(openUpdate: @escaping @MainActor @Sendable (String) -> Void) {
        self.openUpdate = openUpdate
    }

    // The notification center may call these on any thread.

    func userNotificationCenter(
        _ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse
    ) async {
        guard response.actionIdentifier == UNNotificationDefaultActionIdentifier else { return }
        let category = response.notification.request.content.categoryIdentifier
        await openUpdate(category)
    }

    func userNotificationCenter(
        _ center: UNUserNotificationCenter, willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        notification.request.content.categoryIdentifier == UpdateNotification.category ? [.banner, .list] : []
    }
}
