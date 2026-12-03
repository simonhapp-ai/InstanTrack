import Foundation

/// Deterministic parser for quick set input such as "80 x 10", "80kg x 10", "80 kg 10", "82,5×8".
public enum SetInputParser {
    public struct Result: Hashable, Sendable {
        public var weight: Double
        public var reps: Int
        public var unit: WeightUnit?
    }

    public static func parse(_ text: String) -> Result? {
        let pattern = /^\s*(\d{1,4}(?:[.,]\d{1,3})?)\s*(kg|kgs|lb|lbs)?\s*(?:x|×|\*|@|for)?\s*(\d{1,4})\s*(?:reps?|wdh\.?|wiederholungen)?\s*$/
            .ignoresCase()
        guard let match = text.firstMatch(of: pattern),
              let weight = Double(match.1.replacingOccurrences(of: ",", with: ".")),
              let reps = Int(match.3),
              reps > 0, reps <= 1000, weight >= 0, weight < 2000
        else { return nil }
        let unit: WeightUnit? = switch match.2?.lowercased() {
        case "kg", "kgs": .kg
        case "lb", "lbs": .lb
        default: nil
        }
        return Result(weight: weight, reps: reps, unit: unit)
    }
}

/// A food item as extracted from natural language (by Gemini or the deterministic fallback).
public struct FoodParseItem: Codable, Hashable, Sendable {
    public var name: String
    public var quantity: Double
    public var unit: FoodUnit

    public init(name: String, quantity: Double, unit: FoodUnit) {
        self.name = name
        self.quantity = quantity
        self.unit = unit
    }

    /// Grams if the unit is a mass/volume unit; nil for pieces/slices/servings.
    public var grams: Double? {
        switch unit {
        case .g, .ml: quantity
        default: nil
        }
    }
}

public enum FoodUnit: String, Codable, CaseIterable, Sendable, Hashable {
    case g, ml, piece, slice, serving

    /// Maps common spellings (EN/DE) to a unit.
    public static func normalize(_ raw: String) -> FoodUnit? {
        switch raw.trimmingCharacters(in: .whitespaces).lowercased() {
        case "g", "gr", "gram", "grams", "gramm", "grammes": .g
        case "ml", "milliliter", "millilitre", "milliliters": .ml
        case "piece", "pieces", "pc", "pcs", "stück", "stk", "x", "": .piece
        case "slice", "slices", "scheibe", "scheiben": .slice
        case "serving", "servings", "portion", "portionen", "scoop", "scoops": .serving
        default: nil
        }
    }
}

/// Deterministic fallback for food text when AI is unavailable.
/// Handles simple inputs like "250g Skyr, 1 Banane und 30 g Whey".
public enum SimpleFoodTextParser {
    private static let numberWords: [String: Double] = [
        "a": 1, "an": 1, "one": 1, "ein": 1, "eine": 1, "einen": 1, "einem": 1,
        "two": 2, "zwei": 2, "three": 3, "drei": 3, "four": 4, "vier": 4, "five": 5, "fünf": 5,
        "half": 0.5, "halbe": 0.5, "halb": 0.5,
    ]

    public static func parse(_ text: String) -> [FoodParseItem] {
        let separators = /\s*(?:,|;|\n|\+|\band\b|\bund\b|\bwith\b|\bmit\b)\s*/.ignoresCase()
        let cleaned = text
            .replacing(/^(?:i\s+(?:just\s+)?(?:had|ate)|hab(?:e)?\s+(?:gerade\s+)?|ich\s+habe\s+)/.ignoresCase(), with: "")
            .replacing(/\s+(?:gegessen|getrunken)\.?\s*$/.ignoresCase(), with: "")
        return cleaned
            .split(separator: separators)
            .compactMap { parseItem(String($0)) }
    }

    static func parseItem(_ raw: String) -> FoodParseItem? {
        let part = raw.trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters))
        guard !part.isEmpty else { return nil }

        let numeric = /^(\d+(?:[.,]\d+)?)\s*([a-zA-Zäöüß]+)?\s+(.+)$/
        let numericAttached = /^(\d+(?:[.,]\d+)?)(g|ml)\s*(.+)$/.ignoresCase()
        if let match = part.firstMatch(of: numericAttached),
           let quantity = Double(match.1.replacingOccurrences(of: ",", with: ".")),
           let unit = FoodUnit.normalize(String(match.2)) {
            return item(name: String(match.3), quantity: quantity, unit: unit)
        }
        if let match = part.firstMatch(of: numeric),
           let quantity = Double(match.1.replacingOccurrences(of: ",", with: ".")) {
            if let unitText = match.2, let unit = FoodUnit.normalize(String(unitText)) {
                return item(name: String(match.3), quantity: quantity, unit: unit)
            }
            let name = [match.2.map(String.init), String(match.3)].compactMap { $0 }.joined(separator: " ")
            return item(name: name, quantity: quantity, unit: .piece)
        }
        let words = part.split(separator: " ", maxSplits: 1).map(String.init)
        if words.count == 2, let quantity = numberWords[words[0].lowercased()] {
            let rest = words[1].split(separator: " ", maxSplits: 1).map(String.init)
            if rest.count == 2, let unit = FoodUnit.normalize(rest[0]), unit != .piece {
                return item(name: rest[1], quantity: quantity, unit: unit)
            }
            return item(name: words[1], quantity: quantity, unit: .piece)
        }
        return item(name: part, quantity: 1, unit: .serving)
    }

    private static func item(name: String, quantity: Double, unit: FoodUnit) -> FoodParseItem? {
        var trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.lowercased().hasPrefix("of ") { trimmed = String(trimmed.dropFirst(3)) }
        guard !trimmed.isEmpty, quantity > 0, quantity <= 5000 else { return nil }
        return FoodParseItem(name: trimmed, quantity: quantity, unit: unit)
    }
}

/// GTIN/EAN barcode validation (8, 12, 13 or 14 digits with check digit).
public enum BarcodeValidator {
    public static func isValidGTIN(_ code: String) -> Bool {
        let digits = code.compactMap(\.wholeNumberValue)
        guard digits.count == code.count, [8, 12, 13, 14].contains(digits.count) else { return false }
        let body = digits.dropLast()
        let sum = body.reversed().enumerated().reduce(0) { partial, element in
            partial + element.element * (element.offset % 2 == 0 ? 3 : 1)
        }
        let check = (10 - sum % 10) % 10
        return check == digits.last
    }
}
