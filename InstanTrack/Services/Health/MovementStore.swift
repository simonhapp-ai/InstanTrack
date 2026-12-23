import Foundation
import InstanTrackKit

/// Steps and workouts per day ("2026-12-08") from Apple Health, for the flexible goal of past days.
/// Its own file, excluded from backups: Health data stays on this iPhone and is never put into iCloud.
final class MovementStore {
    private let url: URL

    init(fileName: String = "movement.json") {
        let folder = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        url = folder.appendingPathComponent(fileName)
    }

    func load() -> [String: DayMovement] {
        guard let data = try? Data(contentsOf: url) else { return [:] }
        return (try? JSONDecoder().decode([String: DayMovement].self, from: data)) ?? [:]
    }

    func save(_ movement: [String: DayMovement]) {
        guard let data = try? JSONEncoder().encode(movement) else { return }
        do {
            try data.write(to: url, options: [.atomic, .completeFileProtection])
            var target = url
            var values = URLResourceValues()
            values.isExcludedFromBackup = true
            try target.setResourceValues(values)
        } catch {
            // Without the backup flag the file must not stay.
            try? FileManager.default.removeItem(at: url)
        }
    }
}
