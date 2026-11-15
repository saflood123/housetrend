import Foundation
import UserNotifications

enum TaskNotificationScheduler {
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
        (1...7).map { "reminder-\(reminder.id.uuidString)-\($0)" }
    }

    // Repeats weekly at the given time on each active weekday. One notification request per
    // weekday, since UNCalendarNotificationTrigger only repeats on a single weekday at a time.
    static func scheduleReminder(for reminder: Reminder) {
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: identifiers(for: reminder))

        guard reminder.isActive, !reminder.activeWeekdays.isEmpty else { return }

        let timeComponents = Calendar.current.dateComponents([.hour, .minute], from: reminder.time)

        let content = UNMutableNotificationContent()
        content.title = reminder.title.isEmpty ? "Reminder" : reminder.title
        content.sound = .default

        for weekday in reminder.activeWeekdays {
            var components = DateComponents()
            components.hour = timeComponents.hour
            components.minute = timeComponents.minute
            components.weekday = weekday

            let trigger = UNCalendarNotificationTrigger(dateMatching: components, repeats: true)
            let request = UNNotificationRequest(identifier: "reminder-\(reminder.id.uuidString)-\(weekday)", content: content, trigger: trigger)
            center.add(request)
        }
    }

    static func cancelReminder(for reminder: Reminder) {
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: identifiers(for: reminder))
    }
}
