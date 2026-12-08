import Foundation
import UIKit
import InstanTrackKit

/// Everything the app keeps – local first, one JSON file. The backend (later) syncs from here.
nonisolated struct AppData: Codable, Sendable {
    var onboardingDone = false
    var permissionsAsked = false
    var profile: BodyProfile?
    var goals: DailyGoals = .standard
    var goalRule: GoalRule = .standard
    var meals: [Meal] = []
    /// Water in ml per day ("2026-12-08").
    var water: [String: Double] = [:]
    var activities: [Activity] = []
    var friends: [Friend] = []
    var messages: [ChatMessage] = []
    /// The friend's side per day – comes from the backend later; demo friends are simulated.
    var friendDays: [UUID: [String: PersonDay]] = [:]
    /// Products seen via barcode/search, and foods the AI estimated – searchable offline.
    var knownFoods: [FoodItem] = []
    var recentFoodIDs: [String] = []
    var instanTrainConnected = false
    var stepsGoal: Double = 8000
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

/// Meal photos stay on the device (JPEG, ≤ 1 600 px). Only sent photos will be uploaded later.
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
