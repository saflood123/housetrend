import Foundation
import UserNotifications

enum TaskNotificationScheduler {
    // MARK: - Reminder notification actions (Done / Snooze)

    static let reminderCategoryIdentifier = "REMINDER_CATEGORY"
    static let doneActionIdentifier = "REMINDER_DONE"
    private static let snoozeActionPrefix = "REMINDER_SNOOZE_"
    /// In minutes. Edit this list to change the snooze choices shown on the
    /// notification — the identifier/parsing/label logic below all derive from it.
    static let snoozeOptionsMinutes = [10, 30, 60, 120, 180, 300, 480, 720]

    static func snoozeActionIdentifier(minutes: Int) -> String { "\(snoozeActionPrefix)\(minutes)" }

    /// Recovers the snooze length from an action identifier produced above — used by
    /// AppNotificationDelegate to resolve which button was tapped.
    static func snoozeMinutes(fromActionIdentifier identifier: String) -> Int? {
        guard identifier.hasPrefix(snoozeActionPrefix) else { return nil }
        return Int(identifier.dropFirst(snoozeActionPrefix.count))
    }

    private static func snoozeLabel(minutes: Int) -> String {
        guard minutes >= 60 else { return "\(minutes) min" }
        let hours = minutes / 60
        return "\(hours) hour\(hours == 1 ? "" : "s")"
    }

    /// Call once at app launch. Registers the action buttons shown on a reminder's
    /// notification banner — a tick for Done plus a range of snooze lengths, since
    /// reminders in this app have no per-occurrence "done today" state to persist,
    /// Done just dismisses the alert rather than mutating any stored data.
    static func registerNotificationCategories() {
        let done = UNNotificationAction(identifier: doneActionIdentifier, title: "Done", options: [])
        let snoozeActions = snoozeOptionsMinutes.map { minutes in
            UNNotificationAction(
                identifier: snoozeActionIdentifier(minutes: minutes),
                title: "Snooze \(snoozeLabel(minutes: minutes))",
                options: []
            )
        }
        let category = UNNotificationCategory(
            identifier: reminderCategoryIdentifier,
            actions: [done] + snoozeActions,
            intentIdentifiers: [],
            options: []
        )
        UNUserNotificationCenter.current().setNotificationCategories([category])
    }

    /// Re-fires the same notification content after the given number of minutes —
    /// used by the Snooze actions. Not tied to the original reminder's identifier, so
    /// it doesn't disturb that reminder's regular schedule.
    static func snoozeNotification(content: UNNotificationContent, minutes: Int) {
        guard let mutable = content.mutableCopy() as? UNMutableNotificationContent else { return }
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: TimeInterval(minutes * 60), repeats: false)
        let request = UNNotificationRequest(
            identifier: "reminder-snooze-\(UUID().uuidString)",
            content: mutable,
            trigger: trigger
        )
        UNUserNotificationCenter.current().add(request)
    }

    static func requestAuthorizationIfNeeded() {
        let center = UNUserNotificationCenter.current()
        center.getNotificationSettings { settings in
            guard settings.authorizationStatus == .notDetermined else { return }
            center.requestAuthorization(options: [.alert, .sound, .badge]) { _, _ in }
        }
    }

    // Reminds at 9am on the due date. Tasks without a due date, already-done tasks,
    // and due dates already in the past have their reminder cancelled instead.
    static func scheduleReminder(for item: MaintenanceItem) {
        let center = UNUserNotificationCenter.current()
        let identifier = item.id.uuidString

        guard let dueDate = item.dueDate, item.status != .done else {
            center.removePendingNotificationRequests(withIdentifiers: [identifier])
            return
        }

        var components = Calendar.current.dateComponents([.year, .month, .day], from: dueDate)
        components.hour = 9
        components.minute = 0

        guard let triggerDate = Calendar.current.date(from: components), triggerDate > .now else {
            center.removePendingNotificationRequests(withIdentifiers: [identifier])
            return
        }

        let content = UNMutableNotificationContent()
        content.title = "\(item.ticketID): \(item.title)"
        content.body = item.propertyName.isEmpty ? "Task due today" : "Due today — \(item.propertyName)"
        content.sound = .default

        let trigger = UNCalendarNotificationTrigger(dateMatching: components, repeats: false)
        let request = UNNotificationRequest(identifier: identifier, content: content, trigger: trigger)

        center.removePendingNotificationRequests(withIdentifiers: [identifier])
        center.add(request)
    }

    static func cancelReminder(for item: MaintenanceItem) {
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: [item.id.uuidString])
    }

    // Reminds 14 days before an insurance policy's renewal date, at 9am, so there's time to
    // shop around or renew. Policies without an expiry date, or whose reminder date has
    // already passed, have their reminder cancelled instead.
    static func scheduleReminder(for policy: Insurance) {
        let center = UNUserNotificationCenter.current()
        let identifier = "insurance-\(policy.id.uuidString)"

        guard let expiryDate = policy.expiryDate,
              let reminderDate = Calendar.current.date(byAdding: .day, value: -14, to: expiryDate) else {
            center.removePendingNotificationRequests(withIdentifiers: [identifier])
            return
        }

        var components = Calendar.current.dateComponents([.year, .month, .day], from: reminderDate)
        components.hour = 9
        components.minute = 0

        guard let triggerDate = Calendar.current.date(from: components), triggerDate > .now else {
            center.removePendingNotificationRequests(withIdentifiers: [identifier])
            return
        }

        let content = UNMutableNotificationContent()
        content.title = "Insurance renewal due soon"
        let policyName = policy.type.isEmpty ? "Insurance" : policy.type
        content.body = "\(policyName) insurance expires \(expiryDate.formatted(date: .abbreviated, time: .omitted))"
        content.sound = .default

        let trigger = UNCalendarNotificationTrigger(dateMatching: components, repeats: false)
        let request = UNNotificationRequest(identifier: identifier, content: content, trigger: trigger)

        center.removePendingNotificationRequests(withIdentifiers: [identifier])
        center.add(request)
    }

    static func cancelReminder(for policy: Insurance) {
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: ["insurance-\(policy.id.uuidString)"])
    }

    private static func identifiers(for reminder: Reminder) -> [String] {
        (1...7).map { "reminder-\(reminder.id.uuidString)-\($0)" } + ["reminder-\(reminder.id.uuidString)-once"]
    }

    // Repeating reminders fire weekly at the given time on each active weekday (one
    // notification request per weekday, since UNCalendarNotificationTrigger only repeats
    // on a single weekday at a time). Non-repeating reminders fire once on oneTimeDate.
    static func scheduleReminder(for reminder: Reminder) {
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: identifiers(for: reminder))

        guard reminder.isActive else { return }

        let content = UNMutableNotificationContent()
        content.title = reminder.title.isEmpty ? "Reminder" : reminder.title
        content.sound = .default
        content.categoryIdentifier = reminderCategoryIdentifier

        let timeComponents = Calendar.current.dateComponents([.hour, .minute], from: reminder.time)

        if reminder.isRepeating {
            guard !reminder.activeWeekdays.isEmpty else { return }
            for weekday in reminder.activeWeekdays {
                var components = DateComponents()
                components.hour = timeComponents.hour
                components.minute = timeComponents.minute
                components.weekday = weekday

                let trigger = UNCalendarNotificationTrigger(dateMatching: components, repeats: true)
                let request = UNNotificationRequest(identifier: "reminder-\(reminder.id.uuidString)-\(weekday)", content: content, trigger: trigger)
                center.add(request)
            }
        } else {
            guard reminder.oneTimeDate > Date() else { return }
            var components = Calendar.current.dateComponents([.year, .month, .day], from: reminder.oneTimeDate)
            components.hour = timeComponents.hour
            components.minute = timeComponents.minute

            let trigger = UNCalendarNotificationTrigger(dateMatching: components, repeats: false)
            let request = UNNotificationRequest(identifier: "reminder-\(reminder.id.uuidString)-once", content: content, trigger: trigger)
            center.add(request)
        }
    }

    static func cancelReminder(for reminder: Reminder) {
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: identifiers(for: reminder))
    }
}
