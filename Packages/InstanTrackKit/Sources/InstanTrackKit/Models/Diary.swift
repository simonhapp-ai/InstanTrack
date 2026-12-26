import Foundation

/// A calendar day without time zone trouble ("2026-12-08").
public struct LocalDay: Codable, Hashable, Comparable, Sendable, CustomStringConvertible {
    public var year: Int
    public var month: Int
    public var day: Int

    public init(year: Int, month: Int, day: Int) {
        self.year = year
        self.month = month
        self.day = day
    }

    public init(_ date: Date, calendar: Calendar = .current) {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        self.init(year: parts.year ?? 2000, month: parts.month ?? 1, day: parts.day ?? 1)
    }

    /// From `description` ("2026-12-08").
    public init?(_ text: String) {
        let parts = text.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3, (1...12).contains(parts[1]), (1...31).contains(parts[2]) else { return nil }
        self.init(year: parts[0], month: parts[1], day: parts[2])
    }

    /// The day someone means at that moment: until 4 in the morning it is still the evening before.
    public static func running(at date: Date, calendar: Calendar = .current) -> LocalDay {
        let today = LocalDay(date, calendar: calendar)
        return calendar.component(.hour, from: date) < 4 ? today.adding(days: -1, calendar: calendar) : today
    }

    /// Whether something logged at `date` for this day is live. Everything older is added later and changes no flame.
    public func isLive(at date: Date, calendar: Calendar = .current) -> Bool {
        self >= .running(at: date, calendar: calendar) && self <= LocalDay(date, calendar: calendar)
    }

    public func date(calendar: Calendar = .current) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day, hour: 12)) ?? .distantPast
    }

    public func adding(days: Int, calendar: Calendar = .current) -> LocalDay {
        LocalDay(calendar.date(byAdding: .day, value: days, to: date(calendar: calendar)) ?? date(calendar: calendar), calendar: calendar)
    }

    /// Monday-based week id ("2026-W50") – one freeze per person and week.
    public func weekID(calendar: Calendar = .current) -> String {
        var iso = Calendar(identifier: .iso8601)
        iso.timeZone = calendar.timeZone
        let parts = iso.dateComponents([.yearForWeekOfYear, .weekOfYear], from: date(calendar: calendar))
        return "\(parts.yearForWeekOfYear ?? 0)-W\(parts.weekOfYear ?? 0)"
    }

    public static func < (lhs: LocalDay, rhs: LocalDay) -> Bool {
        (lhs.year, lhs.month, lhs.day) < (rhs.year, rhs.month, rhs.day)
    }

    public var description: String { String(format: "%04d-%02d-%02d", year, month, day) }
}

/// The three meals of a day. You choose the meal when sending; the time of day only suggests one.
public enum DaySlot: String, Codable, CaseIterable, Comparable, Sendable {
    case morning, midday, evening

    /// The suggestion: breakfast until 11:00, midday until 17:00, then evening.
    public init(date: Date, calendar: Calendar = .current) {
        let hour = calendar.component(.hour, from: date)
        switch hour {
        case 4..<11: self = .morning
        case 11..<17: self = .midday
        default: self = .evening
        }
    }

    public var title: String {
        switch self {
        case .morning: "Frühstück"
        case .midday: "Mittag"
        case .evening: "Abend"
        }
    }

    /// "Frühstücks-Check-in"
    public var checkInTitle: String { "\(title)s-Check-in" }

    public var symbol: String {
        switch self {
        case .morning: "sunrise.fill"
        case .midday: "sun.max.fill"
        case .evening: "moon.stars.fill"
        }
    }

    public static func < (lhs: DaySlot, rhs: DaySlot) -> Bool {
        allCases.firstIndex(of: lhs)! < allCases.firstIndex(of: rhs)!
    }
}

/// A logbook entry = a check-in: what was eaten, optionally a photo, and who got it.
public struct Meal: Codable, Hashable, Sendable, Identifiable {
    public var id: UUID
    /// When it was logged.
    public var date: Date
    /// The day it belongs to, if that is not the day of `date` (added later, or a late dinner after midnight).
    public var forDay: LocalDay?
    public var slot: DaySlot
    public var items: [LoggedFood]
    /// File name in the app's photo folder (stays on the device until sent).
    public var photoFile: String?
    public var sentTo: [UUID]
    public var note: String?

    public init(id: UUID = UUID(), date: Date, forDay: LocalDay? = nil, slot: DaySlot, items: [LoggedFood], photoFile: String? = nil,
                sentTo: [UUID] = [], note: String? = nil) {
        self.id = id
        self.forDay = forDay
        self.date = date
        self.slot = slot
        self.items = items
        self.photoFile = photoFile
        self.sentTo = sentTo
        self.note = note
    }

    public func day(calendar: Calendar = .current) -> LocalDay { forDay ?? LocalDay(date, calendar: calendar) }
    /// Logged after its day was over: complete in the diary, but it changes no flame.
    public func isAddedLater(calendar: Calendar = .current) -> Bool { !day(calendar: calendar).isLive(at: date, calendar: calendar) }

    public var nutrients: Nutrients { Nutrients.sum(items.map(\.nutrients)) }

    /// "Haferflocken, Banane +1"
    public var title: String {
        let names = items.map(\.food.name)
        guard let first = names.first else { return "Leer" }
        if names.count == 1 { return first }
        if names.count == 2 { return "\(first), \(names[1])" }
        return "\(first), \(names[1]) +\(names.count - 2)"
    }
}

public enum ActivityKind: String, Codable, CaseIterable, Sendable {
    case walking, running, cycling, strength, swimming, hiit, yoga, football, other

    public var title: String {
        switch self {
        case .walking: "Gehen"
        case .running: "Laufen"
        case .cycling: "Radfahren"
        case .strength: "Krafttraining"
        case .swimming: "Schwimmen"
        case .hiit: "HIIT"
        case .yoga: "Yoga"
        case .football: "Fußball"
        case .other: "Sonstiges"
        }
    }

    public var symbol: String {
        switch self {
        case .walking: "figure.walk"
        case .running: "figure.run"
        case .cycling: "figure.outdoor.cycle"
        case .strength: "dumbbell.fill"
        case .swimming: "figure.pool.swim"
        case .hiit: "figure.highintensity.intervaltraining"
        case .yoga: "figure.yoga"
        case .football: "figure.soccer"
        case .other: "figure.mixed.cardio"
        }
    }

    /// Steps per minute the phone counts during this activity (0 = none worth mentioning).
    public var stepsPerMinute: Double {
        switch self {
        case .walking, .football: 100
        case .running: 160
        default: 0
        }
    }

    /// Typical MET (Compendium of Physical Activities 2024, moderate effort).
    public var met: Double {
        switch self {
        case .walking: 3.5
        case .running: 9.0
        case .cycling: 7.0
        case .strength: 5.0
        case .swimming: 7.0
        case .hiit: 8.0
        case .yoga: 2.8
        case .football: 7.0
        case .other: 5.0
        }
    }
}

public enum ActivitySource: String, Codable, Sendable { case manual, appleHealth, instanTrain }

public struct Activity: Codable, Hashable, Sendable, Identifiable {
    public var id: UUID
    public var date: Date
    public var kind: ActivityKind
    public var minutes: Int
    /// Burned energy: measured (Health/InstanTrain) or estimated from MET.
    public var kcal: Double
    public var kcalIsEstimate: Bool
    public var source: ActivitySource

    public init(id: UUID = UUID(), date: Date, kind: ActivityKind, minutes: Int, kcal: Double, kcalIsEstimate: Bool, source: ActivitySource) {
        self.id = id
        self.date = date
        self.kind = kind
        self.minutes = minutes
        self.kcal = kcal
        self.kcalIsEstimate = kcalIsEstimate
        self.source = source
    }

    /// What this activity adds to the day's goal. A MET value includes resting (1 MET), which the base goal
    /// already covers – so estimates count without it. Measured active energy counts as it is.
    public var extraKcal: Double {
        kcalIsEstimate ? (kcal * (kind.met - 1) / kind.met).rounded() : kcal
    }

    /// kcal ≈ MET × kg × hours (gross, resting included).
    public static func estimatedKcal(kind: ActivityKind, minutes: Int, weightKg: Double) -> Double {
        (kind.met * weightKg * Double(minutes) / 60).rounded()
    }
}
