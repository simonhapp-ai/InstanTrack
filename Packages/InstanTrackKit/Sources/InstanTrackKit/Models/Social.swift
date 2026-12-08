import Foundation

public struct Friend: Codable, Hashable, Sendable, Identifiable {
    public var id: UUID
    public var name: String
    /// Avatar colour index (Theme palette) – no profile photos needed.
    public var colorIndex: Int
    /// The day the friendship (and its flame) started.
    public var since: LocalDay
    /// Demo friends until the account/backend exists.
    public var isDemo: Bool

    public init(id: UUID = UUID(), name: String, colorIndex: Int, since: LocalDay, isDemo: Bool = false) {
        self.id = id
        self.name = name
        self.colorIndex = colorIndex
        self.since = since
        self.isDemo = isDemo
    }

    public var initials: String {
        let parts = name.split(separator: " ")
        return parts.prefix(2).compactMap(\.first).map(String.init).joined().uppercased()
    }
}

/// What friends see of a check-in: the meal's numbers and the goal progress – never weight or body data.
public struct CheckInSnapshot: Codable, Hashable, Sendable {
    public var slot: DaySlot
    public var title: String
    public var emojis: String
    public var kcal: Double?
    public var protein: Double?
    public var carbs: Double?
    public var fat: Double?
    /// Share of the day's kcal goal after this meal (0…).
    public var dayProgress: Double
    public var photoFile: String?

    public init(slot: DaySlot, title: String, emojis: String, kcal: Double?, protein: Double?, carbs: Double?, fat: Double?,
                dayProgress: Double, photoFile: String? = nil) {
        self.slot = slot
        self.title = title
        self.emojis = emojis
        self.kcal = kcal
        self.protein = protein
        self.carbs = carbs
        self.fat = fat
        self.dayProgress = dayProgress
        self.photoFile = photoFile
    }

    public init(meal: Meal, dayKcal: Double, goals: DailyGoals) {
        let n = meal.nutrients
        self.init(slot: meal.slot, title: meal.title, emojis: String(meal.items.map(\.food.emoji).prefix(4).joined()),
                  kcal: n.kcal, protein: n.protein, carbs: n.carbs, fat: n.fat,
                  dayProgress: goals.kcal > 0 ? dayKcal / goals.kcal : 0, photoFile: meal.photoFile)
    }
}

public struct ChatMessage: Codable, Hashable, Sendable, Identifiable {
    public enum Kind: Codable, Hashable, Sendable {
        case text(String)
        case checkIn(CheckInSnapshot)
        /// Day done: goal reached (sent automatically with the evening check-in).
        case goalReached
    }

    public var id: UUID
    public var friendID: UUID
    public var fromMe: Bool
    public var date: Date
    public var kind: Kind

    public init(id: UUID = UUID(), friendID: UUID, fromMe: Bool, date: Date, kind: Kind) {
        self.id = id
        self.friendID = friendID
        self.fromMe = fromMe
        self.date = date
        self.kind = kind
    }
}
