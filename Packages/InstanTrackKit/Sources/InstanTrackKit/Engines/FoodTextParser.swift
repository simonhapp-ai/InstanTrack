import Foundation

/// One understood piece of a spoken/typed meal ("zwei Scheiben Vollkornbrot").
public struct ParsedFood: Hashable, Sendable, Identifiable {
    public var id: Int
    /// The words as said for this piece.
    public var text: String
    /// What was left after removing the amount ("vollkornbrot").
    public var query: String
    public var food: FoodItem?
    /// Grams/ml, already resolved (portion × count or said weight).
    public var amount: Double?
    /// No number/unit said – the amount is the food's default portion.
    public var amountIsEstimate: Bool
}

/// German meal text → foods and amounts, entirely on the device (no AI).
/// "200 g Haferflocken mit einer Banane und einem Glas Milch" → 3 items.
/// Unmatched pieces stay with `food == nil` so the UI can offer search (or the AI) for them.
public enum FoodTextParser {
    static let separators = [",", ";", "\n", ". ", " und ", " mit ", " plus ", " sowie ", " dazu ", " + "]
    static let fillers: Set<String> = ["ich", "hab", "habe", "hatte", "gegessen", "getrunken", "heute", "gerade", "noch",
                                       "zum", "fruhstuck", "mittag", "mittagessen", "abendessen", "abend", "morgen", "snack",
                                       "etwa", "ungefahr", "circa", "ca", "so", "eine", "einen", "einem", "einer", "ein", "eins",
                                       "der", "die", "das", "den", "dem", "von", "vom", "aus", "an", "auf", "als", "also", "und",
                                       "dann", "bisschen", "paar", "ganz", "ganze", "ganzen", "gross", "grosse", "grossen",
                                       "kleine", "kleinen", "klein", "mal",
                                       "am", "dazu", "gab", "es", "morgens", "mittags", "nachmittag", "abends", "danach", "spater", "ausserdem"]
    static let articles: [String: Double] = ["ein": 1, "eine": 1, "einen": 1, "einem": 1, "einer": 1, "eins": 1,
                                             "halbe": 0.5, "halben": 0.5, "halber": 0.5, "halb": 0.5, "paar": 2,
                                             "anderthalb": 1.5, "eineinhalb": 1.5]
    /// Spoken unit → grams/ml factor (nil = a household portion resolved per food).
    static let units: [String: Double?] = [
        "g": 1, "gr": 1, "gramm": 1, "kg": 1000, "kilo": 1000, "kilogramm": 1000,
        "ml": 1, "milliliter": 1, "l": 1000, "liter": 1000, "cl": 10,
        "stuck": nil, "scheibe": nil, "scheiben": nil, "glas": nil, "glaser": nil, "tasse": nil, "tassen": nil,
        "schussel": nil, "schusseln": nil, "portion": nil, "portionen": nil, "teller": nil, "becher": nil,
        "dose": nil, "dosen": nil, "flasche": nil, "flaschen": nil, "handvoll": nil, "riegel": nil, "kugel": nil, "kugeln": nil,
        "packung": nil, "el": nil, "essloffel": nil, "tl": nil, "teeloffel": nil, "messloffel": nil, "halfte": nil,
        "tafel": nil, "schale": nil, "tute": nil,
    ]
    static let unitAliases: [String: String] = ["el": "esslöffel", "tl": "teelöffel", "glaser": "glas", "tassen": "tasse",
                                                "scheiben": "scheibe", "schusseln": "schüssel", "portionen": "portion",
                                                "dosen": "dose", "flaschen": "flasche", "kugeln": "kugel"]
    /// Fallback household measures when a food has no matching portion.
    static let genericPortion: [String: Double] = ["esslöffel": 15, "teelöffel": 5, "handvoll": 30, "tasse": 200, "glas": 200,
                                                   "becher": 150, "schüssel": 250, "teller": 350, "portion": 150, "messlöffel": 30]

    public static func parse(_ text: String, library: [FoodItem] = FoodLibrary.foods) -> [ParsedFood] {
        // "1,5 Liter" is a number, not a list separator.
        let decimals = GermanNumbers.digits(in: text.lowercased()).replacing(/(\d),(\d)/) { "\($0.output.1).\($0.output.2)" }
        var pieces = [" " + decimals + " "]
        for separator in separators {
            pieces = pieces.flatMap { $0.components(separatedBy: separator) }
        }
        pieces = pieces.flatMap { splitBeforeWeight($0, library: library) }
        return pieces.enumerated().compactMap { index, piece in
            parsePiece(piece, id: index, library: library)
        }
        .enumerated().map { index, item in var copy = item; copy.id = index; return copy }
    }

    /// Spoken without a comma: "Brokkoli ungefähr 300 g Reis" are two foods, and the weight belongs to the second.
    /// "Reis 300 g" stays one piece.
    private static func splitBeforeWeight(_ piece: String, library: [FoodItem]) -> [String] {
        guard let weight = piece.firstMatch(of: /\d+([.,]\d+)?\s*(g|gr|gramm|kg|kilo|ml|milliliter|l|liter)\s/.ignoresCase()) else { return [piece] }
        let before = String(piece[..<weight.range.lowerBound]), after = String(piece[weight.range.lowerBound...])
        func isFood(_ text: String) -> Bool {
            parsePiece(text, id: 0, library: library).map { FoodLibrary.exactMatch($0.query, in: library) != nil } ?? false
        }
        return isFood(before) && isFood(after) ? [before, after] : [piece]
    }

    static func parsePiece(_ raw: String, id: Int, library: [FoodItem]) -> ParsedFood? {
        let original = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        // Keep "1,5" / "1.5" together, split "200g" into "200 g".
        let spaced = original.replacing(/(\d)([a-zA-Zäöüß])/) { "\($0.output.1) \($0.output.2)" }
        var words = TextNormalizer.normalize(spaced).split(separator: " ").map(String.init)
        guard !words.isEmpty else { return nil }

        var count: Double?
        var unitWord: String?
        var unitFactor: Double??
        var rest: [String] = []
        var index = 0
        while index < words.count {
            let word = words[index]
            if count == nil, let number = Double(word.replacingOccurrences(of: ",", with: ".")) {
                count = number
            } else if count == nil, rest.isEmpty, let value = articles[word] {
                count = value
            } else if unitWord == nil, let factor = units[word] {
                unitWord = unitAliases[word] ?? word
                unitFactor = factor
            } else if !fillers.contains(word) {
                rest.append(word)
            }
            index += 1
        }
        words = rest
        let query = words.joined(separator: " ")
        guard !query.isEmpty else { return nil }

        let food = FoodLibrary.exactMatch(query, in: library) ?? FoodTable.match(query) ?? FoodLibrary.bestMatch(query, in: library)
        var amount: Double?
        var estimate = false
        if let factor = unitFactor ?? nil {
            amount = (count ?? 1) * factor
        } else if let unitWord {
            let n = count ?? 1
            if let portion = food?.portion(named: unitWord) {
                amount = n * portion.amount
            } else if let generic = genericPortion[TextNormalizer.normalize(unitWord)] ?? genericPortion[unitWord] {
                amount = n * generic
                estimate = true
            } else if let food {
                amount = n * food.defaultAmount
                estimate = true
            }
        } else if let food {
            amount = (count ?? 1) * food.defaultAmount
            estimate = count == nil || food.portions.isEmpty
        } else if let count {
            amount = count >= 10 ? count : nil
        }
        return ParsedFood(id: id, text: original, query: query, food: food, amount: amount.map { ($0 * 10).rounded() / 10 },
                          amountIsEstimate: estimate)
    }
}
