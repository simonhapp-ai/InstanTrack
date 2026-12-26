import Foundation
import UIKit
import InstanTrackKit

/// A message on its way to the server; the photo is read from `PhotoStore` when it is sent.
nonisolated struct OutboxItem: Codable, Hashable, Sendable {
    var message: WireMessage
    var photoFile: String?
}

/// Everything the app keeps – local first, one JSON file. Only the social part goes to the server.
/// Every key is optional when decoding, so older files keep loading after new fields are added.
nonisolated struct AppData: Codable, Sendable {
    var onboardingDone = false
    var permissionsAsked = false
    var profile: BodyProfile?
    var goals: DailyGoals = .standard
    var goalRule: GoalRule = .standard
    /// Past days whose result was fixed when the goals changed ("2026-12-08" → goal reached).
    var settledDays: [String: Bool] = [:]
    var meals: [Meal] = []
    /// Water in ml per day ("2026-12-08").
    var water: [String: Double] = [:]
    var activities: [Activity] = []
    var friends: [Friend] = []
    var groups: [ChatGroup] = []
    var messages: [ChatMessage] = []
    /// What the members sent into a group: group → person → day (the messages themselves vanish).
    var groupDays: [UUID: [UUID: [String: PersonDay]]] = [:]
    /// The friend's side per day, recorded when their check-ins arrive (demo friends are simulated).
    var friendDays: [UUID: [String: PersonDay]] = [:]
    /// My check-in slots per friend or group and day – kept although the chat messages vanish.
    var sentSlots: [UUID: [String: Set<DaySlot>]] = [:]
    /// The Instan account (shared with InstanTrain) – nil = no account, friends are demo only.
    var account: Account?
    /// The account signed out last: its chats and flame days here come back when the same person signs in again.
    var formerAccountID: UUID?
    /// Messages waiting to be delivered to the server (local first: the chat shows them at once).
    var outbox: [OutboxItem] = []
    /// Ids of messages already received (a delivery that was not acknowledged is never shown twice).
    var receivedIDs: [UUID] = []
    /// Version of the privacy policy agreed to with the sign-in (`PrivacyPolicy.version`).
    var privacyAccepted: String?
    /// May food photos go to the server for recognition? nil = not asked yet.
    var photoAIConsent: Bool?
    /// May what you say or type about your food go to the server for recognition? nil = not asked yet.
    var textAIConsent: Bool?
    /// My profile picture in `AvatarStore` (nil = none); pending = the server does not have this one yet.
    var avatarVersion: String?
    var avatarPending = false
    /// Products seen via barcode/search, and foods the AI estimated – searchable offline.
    var knownFoods: [FoodItem] = []
    var recentFoodIDs: [String] = []
    var stepsGoal: Double = 8000

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        func value<T: Decodable>(_ key: CodingKeys, _ fallback: T) -> T { (try? c.decodeIfPresent(T.self, forKey: key)) ?? fallback }
        onboardingDone = value(.onboardingDone, false)
        permissionsAsked = value(.permissionsAsked, false)
        profile = value(.profile, nil)
        goals = value(.goals, .standard)
        goalRule = value(.goalRule, .standard)
        settledDays = value(.settledDays, [:])
        meals = value(.meals, [])
        water = value(.water, [:])
        activities = value(.activities, [])
        friends = value(.friends, [])
        groups = value(.groups, [])
        messages = value(.messages, [])
        groupDays = value(.groupDays, [:])
        friendDays = value(.friendDays, [:])
        sentSlots = value(.sentSlots, [:])
        account = value(.account, nil)
        formerAccountID = value(.formerAccountID, nil)
        outbox = value(.outbox, [])
        receivedIDs = value(.receivedIDs, [])
        privacyAccepted = value(.privacyAccepted, nil)
        photoAIConsent = value(.photoAIConsent, nil)
        textAIConsent = value(.textAIConsent, nil)
        avatarVersion = value(.avatarVersion, nil)
        avatarPending = value(.avatarPending, false)
        knownFoods = value(.knownFoods, [])
        recentFoodIDs = value(.recentFoodIDs, [])
        stepsGoal = value(.stepsGoal, 8000)
    }
}

/// Atomic JSON file in Application Support. Writes are debounced off the main thread.
final class LocalStore {
    private let url: URL
    private var pending: Task<Void, Never>?

    init(fileName: String = "instantrack.json") {
        let folder = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        url = folder.appendingPathComponent(fileName)
    }

    func load() -> AppData {
        guard let data = try? Data(contentsOf: url), let decoded = try? JSONDecoder().decode(AppData.self, from: data) else {
            return AppData()
        }
        return decoded
    }

    func save(_ data: AppData) {
        pending?.cancel()
        let url = url
        pending = Task.detached(priority: .utility) {
            try? await Task.sleep(for: .milliseconds(300))
            guard !Task.isCancelled, let encoded = try? JSONEncoder().encode(data) else { return }
            try? encoded.write(to: url, options: [.atomic, .completeFileProtection])
        }
    }
}

/// Meal photos stay on the device (JPEG, ≤ 1 600 px). A photo sent to friends travels once as a smaller copy
/// (`chatJPEG`) and is deleted on the server as soon as the friend's app has fetched it.
enum PhotoStore {
    nonisolated static var folder: URL {
        let url = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Photos")
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    static func save(_ image: UIImage) -> String? {
        let name = UUID().uuidString + ".jpg"
        guard let data = image.resized(maxSide: 1600).jpegData(compressionQuality: 0.8) else { return nil }
        do {
            try data.write(to: folder.appendingPathComponent(name), options: .completeFileProtection)
            return name
        } catch { return nil }
    }

    static func remove(_ name: String) {
        thumbnails.removeObject(forKey: name as NSString)
        try? FileManager.default.removeItem(at: folder.appendingPathComponent(name))
    }

    /// A photo for the server (chat, recognition): ≤ 1 024 px, JPEG ≤ 380 KB, no metadata (UIImage re-encodes without EXIF/GPS).
    static func chatJPEG(_ name: String) -> Data? { image(name).flatMap(serverJPEG) }

    static func serverJPEG(_ photo: UIImage) -> Data? {
        let image = photo.resized(maxSide: 1024)
        var quality: CGFloat = 0.75
        while quality > 0.2 {
            if let data = image.jpegData(compressionQuality: quality), data.count <= 380_000 { return data }
            quality -= 0.1
        }
        return image.resized(maxSide: 720).jpegData(compressionQuality: 0.5)
    }

    private static let thumbnails = NSCache<NSString, UIImage>()

    /// For the chat: small and kept in memory, so scrolling and the 15 s poll never decode again.
    static func thumbnail(_ name: String?) -> UIImage? {
        guard let name else { return nil }
        if let cached = thumbnails.object(forKey: name as NSString) { return cached }
        guard let small = image(name)?.resized(maxSide: 900) else { return nil }
        let ready = small.preparingForDisplay() ?? small
        thumbnails.setObject(ready, forKey: name as NSString)
        return ready
    }

    static func image(_ name: String?) -> UIImage? {
        guard let name else { return nil }
        return UIImage(contentsOfFile: folder.appendingPathComponent(name).path)
    }
}

extension UIImage {
    func resized(maxSide: CGFloat) -> UIImage {
        let longest = max(size.width, size.height)
        guard longest > maxSide else { return self }
        let scale = maxSide / longest
        let target = CGSize(width: size.width * scale, height: size.height * scale)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: target, format: format).image { _ in draw(in: CGRect(origin: .zero, size: target)) }
    }
}
