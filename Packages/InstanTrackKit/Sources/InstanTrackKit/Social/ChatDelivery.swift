import Foundation

/// A row of `track.messages` (InstanTrain's Supabase project, schema `track`).
/// The server is a delivery queue: the recipient's app fetches a message, keeps it on the phone and
/// deletes it on the server (photo included). Snake_case keys = the column names.
/// In a group the server writes one row per member (`track.send_to_group`): `id` differs, `messageID` is the same.
public struct WireMessage: Codable, Hashable, Sendable {
    public var id: UUID
    public var senderID: UUID
    public var recipientID: UUID
    public var kind: String
    public var body: Body
    public var photoPath: String?
    public var sentAt: Date
    public var groupID: UUID?
    public var messageID: UUID?

    public struct Body: Codable, Hashable, Sendable {
        public var text: String?
        public var slot: DaySlot?
        public var title: String?
        public var emojis: String?
        public var kcal: Double?
        public var protein: Double?
        public var carbs: Double?
        public var fat: Double?
        public var dayProgress: Double?
        public var items: [CheckInSnapshot.Item]?
        public var moreItems: Int?
        /// `CaptureOrigin` as text: an unknown one from a newer app must not spoil the message.
        public var origin: String?
        /// "2026-12-25" – only when the meal belongs to the day before it was sent.
        public var day: String?
        /// Reaction: the message, the emoji (nil = taken back) and who wrote the message.
        public var target: UUID?
        public var emoji: String?
        public var author: UUID?

        public init(text: String? = nil, slot: DaySlot? = nil, title: String? = nil, emojis: String? = nil, kcal: Double? = nil,
                    protein: Double? = nil, carbs: Double? = nil, fat: Double? = nil, dayProgress: Double? = nil,
                    items: [CheckInSnapshot.Item]? = nil, moreItems: Int? = nil, origin: String? = nil, day: String? = nil, target: UUID? = nil, emoji: String? = nil,
                    author: UUID? = nil) {
            self.text = text
            self.slot = slot
            self.title = title
            self.emojis = emojis
            self.kcal = kcal
            self.protein = protein
            self.carbs = carbs
            self.fat = fat
            self.dayProgress = dayProgress
            self.items = items
            self.moreItems = moreItems
            self.origin = origin
            self.day = day
            self.target = target
            self.emoji = emoji
            self.author = author
        }

        enum CodingKeys: String, CodingKey {
            case text, slot, title, emojis, kcal, protein, carbs, fat, items, origin, day, target, emoji, author
            case dayProgress = "day_progress"
            case moreItems = "more_items"
        }
    }

    enum CodingKeys: String, CodingKey {
        case id, kind, body
        case senderID = "sender_id"
        case recipientID = "recipient_id"
        case photoPath = "photo_path"
        case sentAt = "sent_at"
        case groupID = "group_id"
        case messageID = "message_id"
    }

    public init(id: UUID, senderID: UUID, recipientID: UUID, kind: String, body: Body, photoPath: String?, sentAt: Date,
                groupID: UUID? = nil, messageID: UUID? = nil) {
        self.id = id
        self.senderID = senderID
        self.recipientID = recipientID
        self.kind = kind
        self.body = body
        self.photoPath = photoPath
        self.sentAt = sentAt
        self.groupID = groupID
        self.messageID = messageID
    }

    /// The chat on the receiving phone, and the id everyone shares.
    public var chatID: UUID { groupID ?? senderID }
    public var sharedID: UUID { messageID ?? id }

    /// Storage path of a message photo – must match the server check (lowercase UUIDs).
    public static func photoPath(sender: UUID, message: UUID) -> String {
        "\(sender.uuidString.lowercased())/\(message.uuidString.lowercased()).jpg"
    }

    public static let maxTextLength = 1000

    /// What I send (nil for nothing to send). Text is trimmed and capped, the photo only travels with a check-in.
    /// `toGroup`: the message goes to the group `message.friendID`; the server knows the members.
    public init?(outgoing message: ChatMessage, from me: UUID, toGroup: Bool = false) {
        guard message.fromMe else { return nil }
        var hasPhoto = false
        switch message.kind {
        case .text(let text):
            let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { return nil }
            kind = "text"
            body = Body(text: String(trimmed.prefix(Self.maxTextLength)))
        case .checkIn(let s):
            kind = "check_in"
            body = Body(slot: s.slot, title: String(s.title.prefix(120)), emojis: String(s.emojis.prefix(16)), kcal: s.kcal,
                        protein: s.protein, carbs: s.carbs, fat: s.fat, dayProgress: s.dayProgress,
                        items: s.items.map { Array($0.prefix(CheckInSnapshot.maxItems)) }, moreItems: s.moreItems, origin: s.origin?.rawValue, day: s.day?.description)
            hasPhoto = s.photoFile != nil
        case .goalReached:
            kind = "goal_reached"
            body = Body()
        case .reacted:
            return nil
        }
        id = message.id
        senderID = me
        recipientID = message.friendID
        sentAt = message.date
        photoPath = hasPhoto ? Self.photoPath(sender: me, message: message.id) : nil
        groupID = toGroup ? message.friendID : nil
        messageID = toGroup ? message.id : nil
    }

    /// My reaction to a received message; `emoji` nil takes it back.
    public init(reaction emoji: String?, to message: ChatMessage, from me: UUID, inGroup: Bool, date: Date) {
        var slot: DaySlot?
        if case .checkIn(let snapshot) = message.kind { slot = snapshot.slot }
        let id = UUID()
        self.init(id: id, senderID: me, recipientID: message.friendID, kind: "reaction",
                  body: Body(slot: slot, target: message.id, emoji: emoji, author: message.senderID ?? message.friendID),
                  photoPath: nil, sentAt: date, groupID: inGroup ? message.friendID : nil, messageID: inGroup ? id : nil)
    }

    public struct Reaction: Hashable, Sendable {
        public var target: UUID
        public var emoji: String?
        public var author: UUID?
        public var slot: DaySlot?

        public init(target: UUID, emoji: String?, author: UUID?, slot: DaySlot?) {
            self.target = target
            self.emoji = emoji
            self.author = author
            self.slot = slot
        }
    }

    /// Set when this row is a reaction (an unreadable emoji counts as taken back).
    public var reaction: Reaction? {
        guard kind == "reaction", let target = body.target else { return nil }
        return Reaction(target: target, emoji: MessageReaction.clean(body.emoji), author: body.author, slot: body.slot)
    }

    /// What I received (nil for unknown kinds from a newer app version). `photoFile` = the downloaded photo on this phone.
    public func incoming(photoFile: String?) -> ChatMessage? {
        let kind: ChatMessage.Kind
        switch self.kind {
        case "text":
            guard let text = body.text?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty else { return nil }
            kind = .text(String(text.prefix(Self.maxTextLength)))
        case "check_in":
            guard let slot = body.slot else { return nil }
            kind = .checkIn(CheckInSnapshot(slot: slot, title: body.title ?? slot.title, emojis: body.emojis ?? "🍽️",
                                            kcal: body.kcal, protein: body.protein, carbs: body.carbs, fat: body.fat,
                                            dayProgress: max(0, body.dayProgress ?? 0), photoFile: photoFile,
                                            items: body.items.map { Array($0.prefix(CheckInSnapshot.maxItems)) },
                                            moreItems: body.moreItems.flatMap { $0 > 0 ? $0 : nil },
                                            origin: body.origin.flatMap(CaptureOrigin.init), day: body.day.flatMap { LocalDay($0) }))
        case "goal_reached":
            kind = .goalReached
        default:
            return nil
        }
        return ChatMessage(id: sharedID, friendID: chatID, senderID: groupID == nil ? nil : senderID, fromMe: false, date: sentAt, kind: kind)
    }
}

/// Snapchat-like chats: a message is there until it was seen and the chat is closed – unless it was saved.
/// Received check-ins wait unopened (big cards); messages and sent ones count as seen once the chat showed them.
public enum ChatRetention {
    /// What remains after closing the chat `friendID` (a friend's or a group's id; or after a restart, for every chat: `friendID` nil).
    public static func afterClosing(_ messages: [ChatMessage], friendID: UUID?) -> [ChatMessage] {
        messages.filter { message in
            if let friendID, message.friendID != friendID { return true }
            return message.saved || message.openedAt == nil
        }
    }
}

/// The friend's side of a flame, recorded when their messages arrive (the messages themselves may vanish).
public enum FlameLog {
    /// The day a check-in counts for: the day it was sent, or the evening before when it says so. Nothing older – what is
    /// added later changes no flame, whatever a message claims.
    public static func day(of snapshot: CheckInSnapshot, sent date: Date, calendar: Calendar = .current) -> LocalDay {
        let sent = LocalDay(date, calendar: calendar)
        return snapshot.day == sent.adding(days: -1, calendar: calendar) ? sent.adding(days: -1, calendar: calendar) : sent
    }

    /// Updates the day record for a received (`fromMe == false`) or sent message.
    public static func record(_ message: ChatMessage, in days: inout [String: PersonDay], calendar: Calendar = .current) {
        guard case .checkIn(let snapshot) = message.kind else { return }
        days[day(of: snapshot, sent: message.date, calendar: calendar).description, default: PersonDay()].sentSlots.insert(snapshot.slot)
    }
}
