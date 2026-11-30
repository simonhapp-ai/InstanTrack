import Foundation

/// A short explainer article ("Verstehen"). Shipped in the app and mirrored in the
/// Supabase `articles` table, so new articles can be published without an app update.
public struct Article: Codable, Hashable, Sendable, Identifiable {
    public var id: UUID
    public var slug: String
    public var title: String
    public var summary: String
    public var body: String
    public var tags: [String]
    public var muscleGroups: [MuscleGroup]
    public var readingMinutes: Int

    public init(id: UUID, slug: String, title: String, summary: String, body: String, tags: [String],
                muscleGroups: [MuscleGroup], readingMinutes: Int) {
        self.id = id
        self.slug = slug
        self.title = title
        self.summary = summary
        self.body = body
        self.tags = tags
        self.muscleGroups = muscleGroups
        self.readingMinutes = readingMinutes
    }

    enum CodingKeys: String, CodingKey {
        case id, slug, title, summary, body, tags
        case muscleGroups = "muscle_groups"
        case readingMinutes = "reading_minutes"
    }

    /// Simple relevance score for search (title > summary > tags > body).
    public func relevance(for query: String) -> Int {
        let words = query.lowercased().split { !$0.isLetter && !$0.isNumber }.map(String.init).filter { $0.count > 2 }
        guard !words.isEmpty else { return 0 }
        var score = 0
        for word in words {
            if title.lowercased().contains(word) { score += 5 }
            if summary.lowercased().contains(word) { score += 3 }
            if tags.contains(where: { $0.lowercased().contains(word) }) { score += 3 }
            if muscleGroups.contains(where: { $0.displayName.lowercased().contains(word) }) { score += 3 }
            if body.lowercased().contains(word) { score += 1 }
        }
        return score
    }
}

public enum ArticleLibrary {
    public static let bundled: [Article] = {
        guard let url = Bundle.module.url(forResource: "articles", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let articles = try? JSONDecoder().decode([Article].self, from: data)
        else {
            assertionFailure("Articles failed to load")
            return []
        }
        return articles
    }()

    public static func search(_ query: String, in articles: [Article] = bundled, limit: Int = 5) -> [Article] {
        articles
            .map { ($0, $0.relevance(for: query)) }
            .filter { $0.1 > 0 }
            .sorted { $0.1 > $1.1 }
            .prefix(limit)
            .map(\.0)
    }

    public static func articles(for muscle: MuscleGroup, in articles: [Article] = bundled) -> [Article] {
        articles.filter { $0.muscleGroups.contains(muscle) }
    }
}
