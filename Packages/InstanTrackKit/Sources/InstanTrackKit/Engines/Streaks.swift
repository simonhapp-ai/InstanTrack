import Foundation

/// The own logbook streak: consecutive days with at least one entry. Today still open never breaks it.
public enum DiaryStreak {
    public static func current(loggedDays: Set<LocalDay>, today: LocalDay, calendar: Calendar = .current) -> Int {
        var day = loggedDays.contains(today) ? today : today.adding(days: -1, calendar: calendar)
        var count = 0
        while loggedDays.contains(day) {
            count += 1
            day = day.adding(days: -1, calendar: calendar)
        }
        return count
    }

    public static func longest(loggedDays: Set<LocalDay>, calendar: Calendar = .current) -> Int {
        var best = 0
        for day in loggedDays where !loggedDays.contains(day.adding(days: -1, calendar: calendar)) {
            var length = 0
            var cursor = day
            while loggedDays.contains(cursor) {
                length += 1
                cursor = cursor.adding(days: 1, calendar: calendar)
            }
            best = max(best, length)
        }
        return best
    }
}

/// What one person did for a friendship on one day.
public struct PersonDay: Codable, Hashable, Sendable {
    /// The meals this person sent to the friend that day.
    public var sentSlots: Set<DaySlot>

    public init(sentSlots: Set<DaySlot> = []) { self.sentSlots = sentSlots }

    public func delivered(required: Set<DaySlot>) -> Bool { required.isSubset(of: sentSlots) }
}

public enum FlameSide: String, Codable, Sendable { case me, friend }

public struct FlameDay: Hashable, Sendable {
    public enum Outcome: Hashable, Sendable {
        /// Both delivered – the flame grew.
        case grew
        /// Someone missed, a freeze kept the flame (who used one).
        case frozen(Set<FlameSide>)
        /// Someone missed without a freeze – back to 0.
        case broken
        /// Nothing to keep (no flame yet) and not both delivered.
        case idle
    }

    public var day: LocalDay
    public var outcome: Outcome
}

public struct FlameState: Hashable, Sendable {
    public var count: Int
    /// Today is done for both → already counted in `count`.
    public var todayComplete: Bool
    public var todayMine: PersonDay
    public var todayFriend: PersonDay
    public var freezesLeftMe: Int
    public var freezesLeftFriend: Int
    public var history: [FlameDay]

    /// Flame at risk: there is one, and today is not done yet.
    public var atRisk: Bool { count > 0 && !todayComplete }

    /// How far today's flame is: three meals, for both.
    public static let stepsPerDay = 6
    public var stepsToday: Int { todayMine.sentSlots.count + todayFriend.sentSlots.count }
    /// 0…1; only full when the day really counts.
    public var progressToday: Double { todayComplete ? 1 : min(0.95, Double(stepsToday) / Double(Self.stepsPerDay)) }
}

/// Flames between two friends (deterministic):
/// a day counts when **both** sent each other breakfast, midday and evening. How much was eaten never matters –
/// nobody should have to hit a number to keep a flame.
/// Each person has `freezesPerWeek` (Mon–Sun) that cover their own missed day automatically –
/// independently of the friend's freeze. A miss without a freeze resets the flame.
/// Today never breaks the flame; it only adds once both are done.
public enum FlameEngine {
    public static let defaultRequired: Set<DaySlot> = Set(DaySlot.allCases)

    public static func evaluate(start: LocalDay, today: LocalDay,
                                me: [LocalDay: PersonDay], friend: [LocalDay: PersonDay],
                                required: Set<DaySlot> = defaultRequired, freezesPerWeek: Int = 1,
                                calendar: Calendar = .current) -> FlameState {
        var count = 0
        var used: [FlameSide: [String: Int]] = [.me: [:], .friend: [:]]
        var history: [FlameDay] = []
        var day = start
        while day < today {
            let mine = me[day]?.delivered(required: required) ?? false
            let theirs = friend[day]?.delivered(required: required) ?? false
            if mine && theirs {
                count += 1
                history.append(FlameDay(day: day, outcome: .grew))
            } else if count == 0 {
                history.append(FlameDay(day: day, outcome: .idle))
            } else {
                let week = day.weekID(calendar: calendar)
                var missing: Set<FlameSide> = []
                if !mine { missing.insert(.me) }
                if !theirs { missing.insert(.friend) }
                let canFreeze = missing.allSatisfy { (used[$0]?[week] ?? 0) < freezesPerWeek }
                if canFreeze {
                    for side in missing { used[side, default: [:]][week, default: 0] += 1 }
                    history.append(FlameDay(day: day, outcome: .frozen(missing)))
                } else {
                    count = 0
                    history.append(FlameDay(day: day, outcome: .broken))
                }
            }
            day = day.adding(days: 1, calendar: calendar)
        }
        let todayMine = me[today] ?? PersonDay()
        let todayFriend = friend[today] ?? PersonDay()
        let complete = todayMine.delivered(required: required) && todayFriend.delivered(required: required)
        if complete { count += 1 }
        let week = today.weekID(calendar: calendar)
        return FlameState(count: count, todayComplete: complete, todayMine: todayMine, todayFriend: todayFriend,
                          freezesLeftMe: max(0, freezesPerWeek - (used[.me]?[week] ?? 0)),
                          freezesLeftFriend: max(0, freezesPerWeek - (used[.friend]?[week] ?? 0)),
                          history: history)
    }
}
