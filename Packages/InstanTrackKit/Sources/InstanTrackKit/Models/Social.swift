import Foundation

public struct Friend: Codable, Hashable, Sendable, Identifiable {
    public var id: UUID
    public var name: String
    /// Avatar colour index (Theme palette) while there is no profile picture.
    public var colorIndex: Int
    /// The day the friendship (and its flame) started.
    public var since: LocalDay
    /// Demo friends until the account/backend exists.
    public var isDemo: Bool
    /// Track Score: one point per photo and person it was sent to. nil = unknown (group members who are no friends).
    public var score: Int?
    /// Version of the profile picture, nil = none.
    public var avatarAt: String?

    public init(id: UUID = UUID(), name: String, colorIndex: Int, since: LocalDay, isDemo: Bool = false, score: Int? = nil, avatarAt: String? = nil) {
        self.id = id
        self.name = name
        self.colorIndex = colorIndex
        self.since = since
        self.isDemo = isDemo
        self.score = score
        self.avatarAt = avatarAt
    }

    public var initials: String {
        let parts = name.split(separator: " ")
        return parts.prefix(2).compactMap(\.first).map(String.init).joined().uppercased()
    }
}

/// A chat with up to 10 people. Members see each other's names, also without being friends.
public struct ChatGroup: Codable, Hashable, Sendable, Identifiable {
    /// Everyone including me.
    public static let maxPeople = 10
    public static let maxNameLength = 40

    public var id: UUID
    public var name: String
    /// Everyone except me.
    public var members: [Friend]
    /// Who may remove people (nil = unknown).
    public var ownerID: UUID?
    public var createdAt: Date
    /// Only demo friends: lives on this phone.
    public var isDemo: Bool

    public init(id: UUID = UUID(), name: String, members: [Friend], ownerID: UUID? = nil, createdAt: Date, isDemo: Bool = false) {
        self.id = id
        self.name = name
        self.members = members
        self.ownerID = ownerID
        self.createdAt = createdAt
        self.isDemo = isDemo
    }

    public static func cleanName(_ name: String) -> String {
        String(name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(maxNameLength))
    }
}

/// What friends see of a check-in: the foods, their numbers and the goal progress – never weight or body data.
public struct CheckInSnapshot: Codable, Hashable, Sendable {
    /// One line of the list ("🍌 Banane · 120 g · 107 kcal").
    public struct Item: Codable, Hashable, Sendable {
        public var emoji: String
        public var name: String
        public var amount: String
        /// nil = unknown, never invented.
        public var kcal: Double?

        public init(emoji: String, name: String, amount: String, kcal: Double?) {
            self.emoji = emoji
            self.name = name
            self.amount = amount
            self.kcal = kcal
        }

        public init(_ food: LoggedFood) {
            self.init(emoji: food.food.emoji, name: String(food.food.name.prefix(40)),
                      amount: (food.amountIsEstimate ? "≈ " : "") + "\(Int(food.amount.rounded())) \(food.food.unit.rawValue)",
                      kcal: food.nutrients.kcal)
        }
    }

    public static let maxItems = 8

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
    /// The foods, at most `maxItems` (nil = sent by an older app version).
    public var items: [Item]?
    /// How many more there were.
    public var moreItems: Int?
    /// Photo, barcode, spoken or searched – decides how the card looks (nil = older app version).
    public var origin: CaptureOrigin?
    /// The day it belongs to when that is not the day it was sent: dinner after midnight.
    public var day: LocalDay?

    public init(slot: DaySlot, title: String, emojis: String, kcal: Double?, protein: Double?, carbs: Double?, fat: Double?,
                dayProgress: Double, photoFile: String? = nil, items: [Item]? = nil, moreItems: Int? = nil, origin: CaptureOrigin? = nil,
                day: LocalDay? = nil) {
        self.origin = origin
        self.day = day
        self.slot = slot
        self.title = title
        self.emojis = emojis
        self.kcal = kcal
        self.protein = protein
        self.carbs = carbs
        self.fat = fat
        self.dayProgress = dayProgress
        self.photoFile = photoFile
        self.items = items
        self.moreItems = moreItems
    }

    public init(meal: Meal, dayKcal: Double, goals: DailyGoals) {
        let n = meal.nutrients
        self.init(slot: meal.slot, title: meal.title, emojis: String(meal.items.map(\.food.emoji).prefix(4).joined()),
                  kcal: n.kcal, protein: n.protein, carbs: n.carbs, fat: n.fat,
                  dayProgress: goals.kcal > 0 ? dayKcal / goals.kcal : 0, photoFile: meal.photoFile,
                  items: meal.items.prefix(Self.maxItems).map(Item.init),
                  moreItems: meal.items.count > Self.maxItems ? meal.items.count - Self.maxItems : nil,
                  origin: meal.photoFile != nil ? .photo : Self.mainOrigin(of: meal.items), day: meal.forDay)
    }

    /// The way most of the foods came in; on a tie the first one.
    static func mainOrigin(of items: [LoggedFood]) -> CaptureOrigin? {
        let counts = Dictionary(items.map { ($0.origin, 1) }, uniquingKeysWith: +)
        let most = counts.values.max()
        return items.first { counts[$0.origin] == most }?.origin
    }
}

/// One person's reaction to a message.
public struct MessageReaction: Codable, Hashable, Sendable {
    /// nil = me.
    public var personID: UUID?
    public var emoji: String

    public init(personID: UUID?, emoji: String) {
        self.personID = personID
        self.emoji = emoji
    }

    public static let choices = ["❤️", "🔥", "💪", "😋", "👏", "😂"]

    /// Exactly one emoji – anything else from outside is dropped.
    public static func clean(_ text: String?) -> String? {
        guard let text, text.count == 1, let first = text.unicodeScalars.first,
              first.properties.isEmojiPresentation || (first.properties.isEmoji && text.unicodeScalars.count > 1 && !first.isASCII)
        else { return nil }
        return text
    }
}

public struct ChatMessage: Codable, Hashable, Sendable, Identifiable {
    public enum Kind: Codable, Hashable, Sendable {
        case text(String)
        case checkIn(CheckInSnapshot)
        /// Goal reached (sent automatically with the meal that completes the day). Just nice to know, no flame needs it.
        case goalReached
        /// Someone reacted to a message of mine that is already gone here (`slot` = it was that check-in).
        case reacted(emoji: String, slot: DaySlot?)
    }

    /// The same on every phone (retries and refetches are recognised, reactions refer to it).
    public var id: UUID
    /// The chat this message belongs to: the friend's id, or the group's id.
    public var friendID: UUID
    /// Who wrote it in a group (nil = me, or a chat of two).
    public var senderID: UUID?
    public var fromMe: Bool
    public var date: Date
    public var kind: Kind
    /// Seen: check-ins are opened as big cards (`isSnap`), everything else counts as seen once the chat showed it.
    /// Seen and not saved → gone when the chat is closed (`ChatRetention`).
    public var openedAt: Date?
    /// Kept in the chat on purpose (only on this phone).
    public var saved: Bool
    /// At most one per person.
    public var reactions: [MessageReaction]

    public init(id: UUID = UUID(), friendID: UUID, senderID: UUID? = nil, fromMe: Bool, date: Date, kind: Kind, openedAt: Date? = nil,
                saved: Bool = false, reactions: [MessageReaction] = []) {
        self.id = id
        self.friendID = friendID
        self.senderID = senderID
        self.reactions = reactions
        self.fromMe = fromMe
        self.date = date
        self.kind = kind
        self.openedAt = openedAt
        self.saved = saved
    }

    private enum CodingKeys: String, CodingKey { case id, friendID, senderID, fromMe, date, kind, openedAt, saved, reactions }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        friendID = try c.decode(UUID.self, forKey: .friendID)
        fromMe = try c.decode(Bool.self, forKey: .fromMe)
        date = try c.decode(Date.self, forKey: .date)
        kind = try c.decode(Kind.self, forKey: .kind)
        openedAt = try c.decodeIfPresent(Date.self, forKey: .openedAt)
        saved = try c.decodeIfPresent(Bool.self, forKey: .saved) ?? false
        senderID = try c.decodeIfPresent(UUID.self, forKey: .senderID)
        reactions = try c.decodeIfPresent([MessageReaction].self, forKey: .reactions) ?? []
    }

    /// Sets, changes or (nil) removes one person's reaction.
    public mutating func react(personID: UUID?, emoji: String?) {
        let index = reactions.firstIndex { $0.personID == personID }
        switch (index, emoji) {
        case (let index?, let emoji?): reactions[index].emoji = emoji
        case (let index?, nil): reactions.remove(at: index)
        case (nil, let emoji?): reactions.append(MessageReaction(personID: personID, emoji: emoji))
        case (nil, nil): break
        }
    }

    public var myReaction: String? { reactions.first { $0.personID == nil }?.emoji }

    /// The line "Lea hat reagiert" – there is nothing to open.
    public var isNotice: Bool {
        if case .reacted = kind { return true }
        return false
    }

    public var isUnopened: Bool { !fromMe && openedAt == nil }

    /// Photo shown in the bubble (a check-in's meal photo).
    public var photoFile: String? {
        if case .checkIn(let snapshot) = kind { return snapshot.photoFile }
        return nil
    }
}
