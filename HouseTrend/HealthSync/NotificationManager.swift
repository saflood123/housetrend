import Foundation
import UIKit
import UserNotifications

/// Singleton that handles local notification permission and delivery for
/// health target achievements. All methods are safe to call from any thread.
final class NotificationManager: NSObject, UNUserNotificationCenterDelegate {

    static let shared = NotificationManager()

    private override init() {
        super.init()
        UNUserNotificationCenter.current().delegate = self
    }

    // MARK: - UNUserNotificationCenterDelegate

    func userNotificationCenter(_ center: UNUserNotificationCenter,
                                willPresent notification: UNNotification,
                                withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .sound])
    }

    // MARK: - Permission

    func requestPermission() {
        Task {
            try? await UNUserNotificationCenter.current()
                .requestAuthorization(options: [.alert, .sound, .badge])
        }
    }

    @discardableResult
    func openSettingsIfDenied() async -> Bool {
        let settings = await UNUserNotificationCenter.current().notificationSettings()
        guard settings.authorizationStatus == .denied else { return false }
        await MainActor.run {
            if let url = URL(string: UIApplication.openSettingsURLString) {
                UIApplication.shared.open(url)
            }
        }
        return true
    }

    // MARK: - Public send methods

    func sendTargetHitNotification(metric: String,
                                   metricKey: String,
                                   value: Double,
                                   target: Double,
                                   formatValue: (Double) -> String) {
        let dedupKey = simpleDedupKey(for: metric)
        let title    = "Target hit!"
        let body     = "Your \(metric) reached \(formatValue(value)) — goal was \(formatValue(target))"
        send(title: title, body: body, scheduleId: "target_hit_\(dedupKey)", dedupKey: dedupKey)
    }

    func sendTargetBelowNotification(metric: String,
                                     metricKey: String,
                                     value: Double,
                                     target: Double,
                                     formatValue: (Double) -> String) {
        let dedupKey = simpleDedupKey(for: metric)
        let title    = "Target hit!"
        let body     = "Your \(metric) is \(formatValue(value)) — below your goal of \(formatValue(target))"
        send(title: title, body: body, scheduleId: "target_below_\(dedupKey)", dedupKey: dedupKey)
    }

    func sendHighRhrWarning(rhr: Double, threshold: Double) {
        let body = "Your RHR is \(Int(rhr)) bpm today — consider a rest day"
        send(title: "Elevated resting heart rate", body: body,
             scheduleId: "high_rhr_warning", dedupKey: "high_rhr")
    }

    // MARK: - Reset (for testing only — do not call in production)

    func resetAllNotificationHistory() {
        let keys = ["steps", "rhr", "high_rhr", "hrv", "vo2max",
                    "zwift_distance", "weight"]
        keys.forEach {
            UserDefaults.standard.removeObject(forKey: "last_notified_\($0)")
            print("[Notifications] Cleared dedup key: last_notified_\($0)")
        }
        print("[Notifications] Reset all notification history")
    }

    // MARK: - Private

    /// Maps a human-readable metric name to a short, stable dedup key.
    private func simpleDedupKey(for metric: String) -> String {
        switch metric.lowercased() {
        case "steps":                       return "steps"
        case "resting heart rate":          return "rhr"
        case "hrv":                         return "hrv"
        case "vo₂ max", "vo2 max":         return "vo2max"
        case "zwift distance":              return "zwift_distance"
        default:                            return metric.lowercased().replacingOccurrences(of: " ", with: "_")
        }
    }

    private func todayString() -> String {
        DateFormatter.localizedString(from: Date(), dateStyle: .short, timeStyle: .none)
    }

    /// Schedules one notification per dedupKey per calendar day.
    /// Check happens synchronously before any async work.
    /// Mark happens inside the UNUserNotificationCenter completion handler
    /// so a failed schedule never burns the dedup slot.
    private func send(title: String, body: String, scheduleId: String, dedupKey: String) {
        let storageKey = "last_notified_\(dedupKey)"
        let today      = todayString()

        guard UserDefaults.standard.string(forKey: storageKey) != today else {
            print("[Notifications] Skipped — already notified for '\(dedupKey)' today")
            return
        }

        let hour = Calendar.current.component(.hour, from: Date())
        guard hour >= 7 && hour < 21 else {
            print("[Notifications] Skipped '\(dedupKey)' — outside quiet hours (hour=\(hour))")
            return
        }

        print("[Notifications] Scheduling '\(dedupKey)': \(title)")

        Task {
            let settings = await UNUserNotificationCenter.current().notificationSettings()
            guard settings.authorizationStatus == .authorized ||
                  settings.authorizationStatus == .provisional else {
                print("[Notifications] Aborting '\(dedupKey)' — not authorized (status \(settings.authorizationStatus.rawValue))")
                return
            }

            let content       = UNMutableNotificationContent()
            content.title     = title
            content.body      = body
            content.sound     = .default

            let trigger = UNTimeIntervalNotificationTrigger(timeInterval: 1, repeats: false)
            let request = UNNotificationRequest(
                identifier: "\(scheduleId)_\(Int(Date().timeIntervalSince1970))",
                content: content, trigger: trigger
            )

            UNUserNotificationCenter.current().add(request) { error in
                if let error {
                    print("[Notifications] Failed '\(dedupKey)': \(error.localizedDescription)")
                } else {
                    // Mark AFTER confirmed scheduling — a failed add never burns the slot.
                    UserDefaults.standard.set(today, forKey: storageKey)
                    print("[Notifications] Sent and marked '\(dedupKey)' for \(today)")
                }
            }
        }
    }
}
