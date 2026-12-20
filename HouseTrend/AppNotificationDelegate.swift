import UserNotifications

/// Single, app-wide UNUserNotificationCenterDelegate. There can only ever be one
/// delegate object per process — this replaces the HealthSync-only
/// NotificationManager's previous self-assignment (which only ever took effect if
/// the user had opened Health mode at least once, and had no action-handling at
/// all), so reminder notification actions (Done/Snooze) work regardless of which
/// app mode is currently showing.
final class AppNotificationDelegate: NSObject, UNUserNotificationCenterDelegate {
    static let shared = AppNotificationDelegate()

    private override init() {
        super.init()
    }

    func activate() {
        UNUserNotificationCenter.current().delegate = self
    }

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        completionHandler([.banner, .sound])
    }

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void
    ) {
        defer { completionHandler() }

        guard response.notification.request.content.categoryIdentifier == TaskNotificationScheduler.reminderCategoryIdentifier else {
            return
        }

        let content = response.notification.request.content
        if response.actionIdentifier == TaskNotificationScheduler.doneActionIdentifier {
            // A repeating reminder has no per-occurrence "done today" state to
            // persist — only a one-time reminder actually gets removed here.
            TasksViewModel.deleteOneTimeReminderIfDone(notificationIdentifier: response.notification.request.identifier)
        } else if let minutes = TaskNotificationScheduler.snoozeMinutes(fromActionIdentifier: response.actionIdentifier) {
            TaskNotificationScheduler.snoozeNotification(content: content, minutes: minutes)
        }
    }
}
