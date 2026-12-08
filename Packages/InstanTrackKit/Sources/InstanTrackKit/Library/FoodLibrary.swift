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
                return w.count >= 3 && nStem.split(separator: " ").contains { $0 == w }
            }) { s = 55 }
            else if query.count >= 3 && name.contains(query) { s = 45 }
            else if qStem.count >= 4 && nStem.contains(qStem) { s = 40 }
            best = max(best, s - (s > 0 ? aliasPenalty : 0))
        }
        return best
    }

    private static func load() -> [FoodItem] {
        guard let url = Bundle.module.url(forResource: "food_library", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let entries = try? JSONDecoder().decode([Entry].self, from: data) else { return [] }
        return entries.map(\.item)
    }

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

        var item: FoodItem {
            var micro: [Micronutrient: Double] = [:]
            for (key, value) in micros ?? [:] { if let m = Micronutrient(rawValue: key) { micro[m] = value } }
            let portionList = (portions ?? []).flatMap { $0.map { Portion(name: $0.key, amount: $0.value) } }
            return FoodItem(id: "lib:\(id)", name: name, emoji: emoji, category: cat, unit: unit ?? .gram,
                            per100: Nutrients(kcal: kcal, protein: p, carbs: c, fat: f, sugar: sug, saturatedFat: sat,
                                              salt: salt, micros: micro),
                            portions: portionList, aliases: aliases ?? [], source: .library)
        }
    }
}
