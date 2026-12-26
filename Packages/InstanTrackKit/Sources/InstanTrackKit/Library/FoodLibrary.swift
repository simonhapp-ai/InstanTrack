import Foundation

/// Everyday foods with friendly names, portions and synonyms (`food_library.json`). The values come from the food table
/// (`bls` = code in `FoodTable`); only foods that the table does not have keep our own reference values.
/// Everything else is found in the table itself. Products with a brand come from Open Food Facts at runtime.
public enum FoodLibrary {
    public static let foods: [FoodItem] = load()

    public static func food(id: String) -> FoodItem? { foods.first { $0.id == id } ?? FoodTable.food(id: id) }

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

    /// For the search field: everyday foods first, then the whole food table. `known`: products and foods you used before.
    public static func searchAll(_ query: String, known: [FoodItem] = [], limit: Int = 40) -> [FoodItem] {
        let q = TextNormalizer.normalize(query)
        guard !q.isEmpty else { return [] }
        let everyday = (foods + known).compactMap { food -> (food: FoodItem, score: Int)? in
            let s = score(q, food)
            // "Kartoffel gebraten" is no bacon: with several words one of them is not enough.
            return s > 0 ? (food, s == partialScore || s == partialScore - 5 ? (q.contains(" ") ? 20 : s) : s) : nil
        }
        // "Reis, gekocht" and the table's "Reis gekocht" side by side would only confuse.
        func plain(_ name: String) -> String { TextNormalizer.normalize(name.replacingOccurrences(of: ",", with: " ")) }
        let shown = Set(everyday.map { plain($0.food.name) })
        let table = FoodTable.search(query, limit: limit, excluding: linkedCodes).filter { !shown.contains(plain($0.food.name)) }
        return (everyday + table)
            .sorted { $0.score != $1.score ? $0.score > $1.score : $0.food.name.count < $1.food.name.count }
            .prefix(limit).map(\.food)
    }

    /// Which food is meant? Your own values → everyday food → product you know → food table → what the AI once estimated. Only when the name
    /// says exactly this food; `estimate` (values the AI saw) decides between preparations. nil = nobody knows it.
    public static func identify(_ query: String, estimate: Nutrients = Nutrients(), known: [FoodItem] = []) -> FoodItem? {
        // Your own values win, but only for exactly this name: your "Brötchen" is no answer to "Brot".
        let q = TextNormalizer.normalize(query)
        let own = known.first { food in food.source == .custom && !q.isEmpty && ([food.name] + food.aliases).contains { TextNormalizer.normalize($0) == q } }
        return own ?? match(query, estimate: estimate, in: foods + known.filter { $0.source != .aiEstimate })
            ?? FoodTable.match(query, kcal: estimate.kcal)
            ?? exactMatch(query, in: known.filter { $0.source == .aiEstimate })
    }

    /// The single best match for a spoken/typed food name, or nil if nothing fits well.
    public static func bestMatch(_ query: String, in foods: [FoodItem] = FoodLibrary.foods) -> FoodItem? {
        let q = TextNormalizer.normalize(query)
        guard !q.isEmpty else { return nil }
        // The plainest name wins a tie: "Nudeln" before "Nudeln mit Pesto".
        // A name before its comma counts: "Nudeln, gekocht" is as plain as "Nudeln".
        func length(_ food: FoodItem) -> Int { food.name.prefix { $0 != "," && $0 != "(" }.count }
        let best = foods.map { ($0, score(q, $0), length($0)) }.max { ($0.1, -$0.2) < ($1.1, -$1.2) }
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

    /// The library food for an AI result that brings own values. The library wins – except when the AI clearly describes a
    /// richer preparation than the plain food ("Hähnchen" with 250 kcal and carbs is breaded, not a lean breast): then the
    /// library's version of that preparation counts, or nil = keep the AI's estimate. Only for meat, fish & co.: there the
    /// preparation decides; elsewhere such a gap is usually the AI's mistake (dry instead of cooked rice).
    public static func match(_ query: String, estimate: Nutrients, in foods: [FoodItem] = FoodLibrary.foods) -> FoodItem? {
        guard let plain = exactMatch(query, in: foods) else { return nil }
        guard plain.category == .protein, plain.isBundled, let base = plain.per100.kcal, let kcal = estimate.kcal,
              kcal >= base * 1.3, kcal - base >= 40,
              // More than that is a value for the whole portion, not for 100 g.
              kcal <= base * 2.2,
              let protein = estimate.protein, let carbs = estimate.carbs, let fat = estimate.fat,
              abs(4 * protein + 4 * carbs + 9 * fat - kcal) <= kcal * 0.25 else { return plain }
        let stem = stemmed(query)
        return foods.first { food in
            food.category == .protein && food.id != plain.id && stemmed(String(food.name.prefix { $0 != "," && $0 != "(" })) == stem
                && food.per100.kcal.map { abs($0 - kcal) <= kcal * 0.2 } == true
        }
    }

    private static func stemmed(_ text: String) -> String {
        TextNormalizer.normalize(text).split(separator: " ").map { TextNormalizer.stem(String($0)) }.joined(separator: " ")
    }

    /// Words that connect foods but never name one ("Nudeln mit Tomatensoße").
    private static let fillers: Set<String> = ["mit", "und", "ohne", "auf", "aus", "dem", "der", "die", "das", "von", "vom", "zum"]

    private static let partialScore = 55

    static func score(_ query: String, _ food: FoodItem) -> Int {
        let names = [food.name] + food.aliases
        var best = 0
        for (index, raw) in names.enumerated() {
            let name = TextNormalizer.normalize(raw)
            // "Cheddar" finds Gouda too, but after the real Cheddar.
            let aliasPenalty = index == 0 ? 0 : similarNames.contains(name) ? 45 : 5
            let qStem = query.split(separator: " ").map { TextNormalizer.stem(String($0)) }.joined(separator: " ")
            let nStem = name.split { " ,()".contains($0) }.map { TextNormalizer.stem(String($0)) }.joined(separator: " ")
            var s = 0
            if name == query { s = 100 }
            // The stem of "Brötchen" is "Brot".
            else if nStem == qStem { s = 92 }
            else if name.hasPrefix(query) { s = 85 }
            else if name.split(separator: " ").contains(where: { $0.hasPrefix(query) || TextNormalizer.stem(String($0)) == qStem }) { s = 70 }
            else if query.split(separator: " ").contains(where: { word in
                let w = TextNormalizer.stem(String(word))
                return w.count >= 3 && !fillers.contains(String(word)) && nStem.split(separator: " ").contains { $0 == w }
            }) { s = partialScore }
            else if query.count >= 3 && name.contains(query) { s = 45 }
            else if qStem.count >= 4 && nStem.contains(qStem) { s = 40 }
            best = max(best, s - (s > 0 ? aliasPenalty : 0))
        }
        return best
    }

    private static func load() -> [FoodItem] { entries.map(\.item) }

    /// Names that only lead to something close ("Cheddar" → Gouda): good for searching, wrong as an identity.
    private static let similarNames = Set(entries.flatMap { $0.similar ?? [] }.map(TextNormalizer.normalize))

    /// Already in the library under a friendlier name.
    private static let linkedCodes = Set(entries.compactMap(\.bls))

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
        /// Row of the food table with the values. `kcal`, `p`, … are then only the fallback.
        var bls: String?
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
            let measured = bls.flatMap(FoodTable.nutrients(code:))
            return FoodItem(id: "lib:\(id)", name: name, emoji: emoji, category: cat, unit: unit ?? .gram,
                            per100: measured ?? Nutrients(kcal: kcal, protein: p, carbs: c, fat: f, sugar: sug, saturatedFat: sat,
                                                          salt: salt, micros: micro),
                            portions: portionList, aliases: (aliases ?? []) + (similar ?? []), source: measured == nil ? .library : .table)
        }
    }
}
