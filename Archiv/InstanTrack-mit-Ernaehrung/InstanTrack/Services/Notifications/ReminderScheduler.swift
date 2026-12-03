import Foundation
import UserNotifications

/// Minimal, opt-in workout reminder. No push server, no marketing notifications.
@MainActor
final class ReminderScheduler {
    static let identifier = "workout-reminder"
    private let center = UNUserNotificationCenter.current()

    /// Schedules a daily reminder at the given time. Returns false if permission was denied.
    func enableDailyReminder(hour: Int, minute: Int) async -> Bool {
        let granted = (try? await center.requestAuthorization(options: [.alert, .sound])) ?? false
        guard granted else { return false }
        let content = UNMutableNotificationContent()
        content.title = "Zeit fürs Training"
        content.body = "Dein letztes Training wartet – mach da weiter, wo du aufgehört hast."
        content.sound = .default
        var components = DateComponents()
        components.hour = hour
        components.minute = minute
        let trigger = UNCalendarNotificationTrigger(dateMatching: components, repeats: true)
        center.removePendingNotificationRequests(withIdentifiers: [Self.identifier])
        do {
            try await center.add(UNNotificationRequest(identifier: Self.identifier, content: content, trigger: trigger))
            return true
        } catch {
            return false
        }
    }

    func disableReminder() {
        center.removePendingNotificationRequests(withIdentifiers: [Self.identifier])
    }
}
