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

    /// Also the server id: one message per recipient, so retries and refetches are recognised.
    public var id: UUID
    public var friendID: UUID
    public var fromMe: Bool
    public var date: Date
    public var kind: Kind
    /// Seen in the chat: received ones are opened with a tap, sent ones count as seen once shown.
    /// Seen and not saved → gone when the chat is closed (`ChatRetention`).
    public var openedAt: Date?
    /// Kept in the chat on purpose (only on this phone).
    public var saved: Bool

    public init(id: UUID = UUID(), friendID: UUID, fromMe: Bool, date: Date, kind: Kind, openedAt: Date? = nil, saved: Bool = false) {
        self.id = id
        self.friendID = friendID
        self.fromMe = fromMe
        self.date = date
        self.kind = kind
        self.openedAt = openedAt
        self.saved = saved
    }

    private enum CodingKeys: String, CodingKey { case id, friendID, fromMe, date, kind, openedAt, saved }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        friendID = try c.decode(UUID.self, forKey: .friendID)
        fromMe = try c.decode(Bool.self, forKey: .fromMe)
        date = try c.decode(Date.self, forKey: .date)
        kind = try c.decode(Kind.self, forKey: .kind)
        openedAt = try c.decodeIfPresent(Date.self, forKey: .openedAt)
        saved = try c.decodeIfPresent(Bool.self, forKey: .saved) ?? false
    }

    public var isUnopened: Bool { !fromMe && openedAt == nil }

    /// Photo shown in the bubble (a check-in's meal photo).
    public var photoFile: String? {
        if case .checkIn(let snapshot) = kind { return snapshot.photoFile }
        return nil
    }
}
