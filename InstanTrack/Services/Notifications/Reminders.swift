import Foundation
import UserNotifications
import InstanTrackKit

/// Local reminders for the three check-ins (morning · midday · evening). Opt-in at the start.
enum Reminders {
    static let times: [DaySlot: (Int, Int)] = [.morning: (9, 0), .midday: (13, 30), .evening: (19, 30)]

    static func requestAndSchedule() async -> Bool {
        let center = UNUserNotificationCenter.current()
        let granted = (try? await center.requestAuthorization(options: [.alert, .sound, .badge])) ?? false
        if granted { schedule() }
        return granted
    }

    static func schedule() {
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: DaySlot.allCases.map { "checkin.\($0.rawValue)" })
        for slot in DaySlot.allCases {
            guard let (hour, minute) = times[slot] else { continue }
            let content = UNMutableNotificationContent()
            content.title = "\(slot.title)s-Check-in"
            content.body = slot == .evening ? "Noch ein Foto fürs Tagebuch – und deine Flammen sind sicher 🔥"
                                            : "Was gab's? Ein Foto reicht – deine Freunde warten 🔥"
            content.sound = .default
            let trigger = UNCalendarNotificationTrigger(dateMatching: DateComponents(hour: hour, minute: minute), repeats: true)
            center.add(UNNotificationRequest(identifier: "checkin.\(slot.rawValue)", content: content, trigger: trigger))
        }
    }
}
