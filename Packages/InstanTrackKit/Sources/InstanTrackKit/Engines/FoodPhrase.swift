import Foundation

/// What is typed into a search field: the food, and how much of it if that was typed too ("200 g Reis", "2 Äpfel", "Milch 1 Glas").
public struct FoodPhrase: Hashable, Sendable {
    /// Only the food – what to search for.
    public let name: String
    private var count: Double?
    /// Normalised unit as typed ("scheiben"), nil = pieces.
    private var unit: String?

    public init(_ text: String) {
        // "200g" is a number and a unit; "B12" stays a word.
        var words = text.replacing(/(^|\s)(\d+(?:[.,]\d+)?)(\p{L}+)/) { "\($0.output.1)\($0.output.2) \($0.output.3)" }
            .split(whereSeparator: \.isWhitespace).map(String.init)
        if words.count >= 2, let number = Self.number(words[0]) {
            if words.count >= 3, let known = Self.unit(words[1]) {
                (count, unit) = (number, known)
                words.removeFirst(2)
            // "1,5 % Milch" says nothing about the amount, and "200 g" alone is no food.
            } else if !words[1].hasPrefix("%"), words.count >= 3 || Self.unit(words[1]).map(Self.isMeasure) != true {
                count = number
                words.removeFirst()
            }
        } else if words.count >= 3, let known = Self.unit(words[words.count - 1]), let number = Self.number(words[words.count - 2]) {
            (count, unit) = (number, known)
            words.removeLast(2)
        }
        name = words.joined(separator: " ")
    }

    /// The typed amount in g/ml for this food, nil = none typed.
    public func amount(for food: FoodItem) -> Double? {
        guard let count, count > 0 else { return nil }
        let grams: Double
        if let unit {
            if let factor = FoodTextParser.units[unit] ?? nil {
                grams = count * factor
            } else {
                let word = FoodTextParser.unitAliases[unit] ?? unit
                let general = FoodTextParser.genericPortion.first { TextNormalizer.normalize($0.key) == TextNormalizer.normalize(word) }?.value
                grams = count * (food.portion(named: word)?.amount ?? general ?? food.defaultAmount)
            }
        } else {
            // The number belongs to the name: "7 Up", "5 Minuten Terrine".
            let number = count.formatted(.number.locale(Locale(identifier: "de_DE")).grouping(.never))
            guard !TextNormalizer.words(food.name).contains(number) else { return nil }
            // "150 Reis" means grams, "2 Reis" two portions.
            grams = count >= 20 ? count : count * food.defaultAmount
        }
        return min(5000, max(1, (grams * 10).rounded() / 10))
    }

    private static func number(_ word: String) -> Double? {
        if let value = Double(word.replacingOccurrences(of: ",", with: ".")), value.isFinite { return value }
        if word == "½" { return 0.5 }
        return FoodTextParser.articles[TextNormalizer.normalize(word)] ?? GermanNumbers.value(of: word.lowercased()).map(Double.init)
    }

    private static func unit(_ word: String) -> String? {
        let key = TextNormalizer.normalize(word).trimmingCharacters(in: .punctuationCharacters)
        return FoodTextParser.units.index(forKey: key) == nil ? nil : key
    }

    /// Gram, litre … – not "Riegel" or "Kugel", which can be the food itself.
    private static func isMeasure(_ unit: String) -> Bool { (FoodTextParser.units[unit] ?? nil) != nil }
}
