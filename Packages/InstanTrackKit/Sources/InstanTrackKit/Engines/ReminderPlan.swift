import Foundation

/// When to ask for a meal: one reminder per meal for the next days, never for one that is already in the diary.
/// Planned as single dates (a repeating one could not be skipped) and rebuilt whenever something changes.
public enum ReminderPlan {
    public struct Reminder: Hashable, Sendable {
        public var day: LocalDay
        public var slot: DaySlot
        public var hour: Int
        public var minute: Int

        public var id: String { "checkin.\(day).\(slot.rawValue)" }
    }

    /// iOS keeps 64 at most.
    public static let days = 14
    static let times: [DaySlot: (hour: Int, minute: Int)] = [.morning: (9, 0), .midday: (13, 30), .evening: (19, 30)]

    public static func upcoming(now: Date, trackedToday: Set<DaySlot>, calendar: Calendar = .current) -> [Reminder] {
        let today = LocalDay(now, calendar: calendar)
        let clock = calendar.dateComponents([.hour, .minute], from: now)
        let minutes = (clock.hour ?? 0) * 60 + (clock.minute ?? 0)
        return (0..<days).flatMap { offset in
            DaySlot.allCases.compactMap { slot in
                guard let time = times[slot] else { return nil }
                if offset == 0, trackedToday.contains(slot) || time.hour * 60 + time.minute <= minutes { return nil }
                return Reminder(day: today.adding(days: offset, calendar: calendar), slot: slot, hour: time.hour, minute: time.minute)
            }
        }
    }
}
