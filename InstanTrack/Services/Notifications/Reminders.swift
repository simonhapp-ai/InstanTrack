import Foundation
import UserNotifications
import InstanTrackKit

/// Local reminders for the three meals. Opt-in at the start. Which ones: `ReminderPlan` – never for a meal that is already in.
enum Reminders {
    static func requestAndSchedule() async -> Bool {
        let center = UNUserNotificationCenter.current()
        let granted = (try? await center.requestAuthorization(options: [.alert, .sound, .badge])) ?? false
        if granted { schedule(hasFriends: false, trackedToday: []) }
        return granted
    }

    /// Whenever the app opens and whenever a meal comes or goes.
    static func refresh(hasFriends: Bool, trackedToday: Set<DaySlot>) async {
        guard UIPreview.name == nil,
              await UNUserNotificationCenter.current().notificationSettings().authorizationStatus == .authorized else { return }
        schedule(hasFriends: hasFriends, trackedToday: trackedToday)
    }

    private static func schedule(hasFriends: Bool, trackedToday: Set<DaySlot>) {
        let center = UNUserNotificationCenter.current()
        // The meal reminders are the only notifications of the app; this also clears the repeating ones of older versions.
        center.removeAllPendingNotificationRequests()
        for reminder in ReminderPlan.upcoming(now: .now, trackedToday: trackedToday) {
            let content = UNMutableNotificationContent()
            content.title = reminder.slot.checkInTitle
            content.body = hasFriends ? "Was gab's? Ein Foto reicht – so bleiben eure Flammen an 🔥" : "Was gab's? Ein Foto reicht."
            content.sound = .default
            let date = DateComponents(year: reminder.day.year, month: reminder.day.month, day: reminder.day.day, hour: reminder.hour, minute: reminder.minute)
            center.add(UNNotificationRequest(identifier: reminder.id, content: content,
                                             trigger: UNCalendarNotificationTrigger(dateMatching: date, repeats: false)))
        }
    }
}
