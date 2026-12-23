import Foundation

/// The bundled generic food library (reference values per 100 g/ml, see `food_library.json`).
/// Products with a brand come from Open Food Facts at runtime.
public enum FoodLibrary {
    public static let foods: [FoodItem] = load()

    public static func food(id: String) -> FoodItem? { foods.first { $0.id == id } }

    /// Ranked search: exact name → name prefix → word prefix → alias → contains.
    public static func search(_ query: String, in foods: [FoodItem] = FoodLibrary.foods, limit: Int = 30) -> [FoodItem] {
        let q = TextNormalizer.normalize(query)
        guard !q.isEmpty else { return [] }
        let scored = foods.compactMap { food -> (FoodItem, Int)? in
            let s = score(q, food)
            return s > 0 ? (food, s) : nil
        }
        return scored.sorted { $0.1 != $1.1 ? $0.1 > $1.1 : $0.0.name < $1.0.name }.prefix(limit).map(\.0)
    }

    /// The single best match for a spoken/typed food name, or nil if nothing fits well.
    public static func bestMatch(_ query: String, in foods: [FoodItem] = FoodLibrary.foods) -> FoodItem? {
        let q = TextNormalizer.normalize(query)
        guard !q.isEmpty else { return nil }
        let best = foods.map { ($0, score(q, $0)) }.max { $0.1 < $1.1 }
        guard let best, best.1 >= 40 else { return nil }
        return best.0
    }

    /// Only when the whole query is a name of the food – "Lachs-Nigiri" is not "Lachs", "Apfelsaft" is not "Orangensaft".
    /// For AI results that bring own values.
    public static func exactMatch(_ query: String, in foods: [FoodItem] = FoodLibrary.foods) -> FoodItem? {
        let q = TextNormalizer.normalize(query), stem = stemmed(query)
        guard !q.isEmpty else { return nil }
        func names(_ food: FoodItem) -> [String] { food.aliases.map(TextNormalizer.normalize).filter { !similarNames.contains($0) } }
        // As written first: the stem of "Brötchen" is "Brot". Then plurals and "Reis, gekocht" without its addition.
        return foods.first { TextNormalizer.normalize($0.name) == q }
            ?? foods.first { names($0).contains(q) }
            ?? foods.first { stemmed($0.name) == stem || stemmed(String($0.name.prefix { $0 != "," && $0 != "(" })) == stem }
            ?? foods.first { names($0).contains { stemmed($0) == stem } }
    }

    private static func stemmed(_ text: String) -> String {
        TextNormalizer.normalize(text).split(separator: " ").map { TextNormalizer.stem(String($0)) }.joined(separator: " ")
    }

    /// Words that connect foods but never name one ("Nudeln mit Tomatensoße").
    private static let fillers: Set<String> = ["mit", "und", "ohne", "auf", "aus", "dem", "der", "die", "das", "von", "vom", "zum"]

    static func score(_ query: String, _ food: FoodItem) -> Int {
        let names = [food.name] + food.aliases
        var best = 0
        for (index, raw) in names.enumerated() {
            let name = TextNormalizer.normalize(raw)
            let aliasPenalty = index == 0 ? 0 : 5
            let qStem = query.split(separator: " ").map { TextNormalizer.stem(String($0)) }.joined(separator: " ")
            let nStem = name.split(separator: " ").map { TextNormalizer.stem(String($0)) }.joined(separator: " ")
            var s = 0
            if name == query || nStem == qStem { s = 100 }
            else if name.hasPrefix(query) { s = 85 }
            else if name.split(separator: " ").contains(where: { $0.hasPrefix(query) || TextNormalizer.stem(String($0)) == qStem }) { s = 70 }
            else if query.split(separator: " ").contains(where: { word in
                let w = TextNormalizer.stem(String(word))
                return w.count >= 3 && !fillers.contains(String(word)) && nStem.split(separator: " ").contains { $0 == w }
            }) { s = 55 }
            else if query.count >= 3 && name.contains(query) { s = 45 }
            else if qStem.count >= 4 && nStem.contains(qStem) { s = 40 }
            best = max(best, s - (s > 0 ? aliasPenalty : 0))
        }
        return best
    }

    private static func load() -> [FoodItem] { entries.map(\.item) }

    /// Names that only lead to something close ("Cheddar" → Gouda): good for searching, wrong as an identity.
    private static let similarNames = Set(entries.flatMap { $0.similar ?? [] }.map(TextNormalizer.normalize))

    private static let entries: [Entry] = {
        guard let url = Bundle.module.url(forResource: "food_library", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let entries = try? JSONDecoder().decode([Entry].self, from: data) else { return [] }
        return entries
    }()

    /// Compact JSON row – easy to edit and review by hand.
    struct Entry: Decodable {
        var id: String
        var name: String
        var emoji: String
        var cat: FoodCategory
        var unit: MeasureUnit?
        var kcal: Double
        var p: Double
        var c: Double
        var f: Double
        var sug: Double?
        var sat: Double?
        var salt: Double?
        var micros: [String: Double]?
        var portions: [[String: Double]]?
        var aliases: [String]?
        /// Found by the search too, but not the same food.
        var similar: [String]?

        var item: FoodItem {
            var micro: [Micronutrient: Double] = [:]
            for (key, value) in micros ?? [:] { if let m = Micronutrient(rawValue: key) { micro[m] = value } }
            let portionList = (portions ?? []).flatMap { $0.map { Portion(name: $0.key, amount: $0.value) } }
            return FoodItem(id: "lib:\(id)", name: name, emoji: emoji, category: cat, unit: unit ?? .gram,
                            per100: Nutrients(kcal: kcal, protein: p, carbs: c, fat: f, sugar: sug, saturatedFat: sat,
                                              salt: salt, micros: micro),
                            portions: portionList, aliases: (aliases ?? []) + (similar ?? []), source: .library)
        }
    }
}
