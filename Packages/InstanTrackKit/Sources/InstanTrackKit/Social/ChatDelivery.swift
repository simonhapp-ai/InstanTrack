import Foundation

/// A row of `track.messages` (InstanTrain's Supabase project, schema `track`).
/// The server is a delivery queue: the recipient's app fetches a message, keeps it on the phone and
/// deletes it on the server (photo included). Snake_case keys = the column names.
public struct WireMessage: Codable, Hashable, Sendable {
    public var id: UUID
    public var senderID: UUID
    public var recipientID: UUID
    public var kind: String
    public var body: Body
    public var photoPath: String?
    public var sentAt: Date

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

        public init(text: String? = nil, slot: DaySlot? = nil, title: String? = nil, emojis: String? = nil, kcal: Double? = nil,
                    protein: Double? = nil, carbs: Double? = nil, fat: Double? = nil, dayProgress: Double? = nil) {
            self.text = text
            self.slot = slot
            self.title = title
            self.emojis = emojis
            self.kcal = kcal
            self.protein = protein
            self.carbs = carbs
            self.fat = fat
            self.dayProgress = dayProgress
        }

        enum CodingKeys: String, CodingKey {
            case text, slot, title, emojis, kcal, protein, carbs, fat
            case dayProgress = "day_progress"
        }
    }

    enum CodingKeys: String, CodingKey {
        case id, kind, body
        case senderID = "sender_id"
        case recipientID = "recipient_id"
        case photoPath = "photo_path"
        case sentAt = "sent_at"
    }

    public init(id: UUID, senderID: UUID, recipientID: UUID, kind: String, body: Body, photoPath: String?, sentAt: Date) {
        self.id = id
        self.senderID = senderID
        self.recipientID = recipientID
        self.kind = kind
        self.body = body
        self.photoPath = photoPath
        self.sentAt = sentAt
    }

    /// Storage path of a message photo – must match the server check (lowercase UUIDs).
    public static func photoPath(sender: UUID, message: UUID) -> String {
        "\(sender.uuidString.lowercased())/\(message.uuidString.lowercased()).jpg"
    }

    public static let maxTextLength = 1000

    /// What I send (nil for nothing to send). Text is trimmed and capped, the photo only travels with a check-in.
    public init?(outgoing message: ChatMessage, from me: UUID) {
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
                        protein: s.protein, carbs: s.carbs, fat: s.fat, dayProgress: s.dayProgress)
            hasPhoto = s.photoFile != nil
        case .goalReached:
            kind = "goal_reached"
            body = Body()
        }
        id = message.id
        senderID = me
        recipientID = message.friendID
        sentAt = message.date
        photoPath = hasPhoto ? Self.photoPath(sender: me, message: message.id) : nil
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
                                            dayProgress: max(0, body.dayProgress ?? 0), photoFile: photoFile))
        case "goal_reached":
            kind = .goalReached
        default:
            return nil
        }
        return ChatMessage(id: id, friendID: senderID, fromMe: false, date: sentAt, kind: kind)
    }
}

/// Snapchat-like chats: a message is there until it was seen and the chat is closed – unless it was saved.
/// Received messages wait unopened (tap to open); sent ones count as seen once they were shown.
public enum ChatRetention {
    /// What remains after closing the chat with `friendID` (or after a restart, for every chat: `friendID` nil).
    public static func afterClosing(_ messages: [ChatMessage], friendID: UUID?) -> [ChatMessage] {
        messages.filter { message in
            if let friendID, message.friendID != friendID { return true }
            return message.saved || message.openedAt == nil
        }
    }

    /// Photo files that only belonged to removed *received* messages (sent ones show the diary's meal photo).
    public static func orphanedPhotos(before: [ChatMessage], after: [ChatMessage]) -> Set<String> {
        let kept = Set(after.compactMap(\.photoFile))
        return Set(before.filter { !$0.fromMe }.compactMap(\.photoFile)).subtracting(kept)
    }
}

/// The friend's side of a flame, recorded when their messages arrive (the messages themselves may vanish).
public enum FlameLog {
    /// Updates the day record for a received (`fromMe == false`) or sent message.
    public static func record(_ message: ChatMessage, in days: inout [String: PersonDay], calendar: Calendar = .current) {
        let key = LocalDay(message.date, calendar: calendar).description
        switch message.kind {
        case .checkIn(let snapshot): days[key, default: PersonDay()].sentSlots.insert(snapshot.slot)
        case .goalReached: days[key, default: PersonDay()].goalMet = true
        case .text: break
        }
    }
}
