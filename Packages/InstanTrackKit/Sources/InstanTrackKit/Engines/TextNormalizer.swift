import Foundation

/// Lower-case, umlaut-folded, punctuation-free text for matching ("Gläser" → "glaser").
public enum TextNormalizer {
    public static func normalize(_ text: String) -> String {
        let folded = text.lowercased()
            .replacingOccurrences(of: "ß", with: "ss")
            .folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "de_DE"))
        let cleaned = folded.unicodeScalars.map { CharacterSet.alphanumerics.contains($0) || $0 == "," || $0 == "." ? Character($0) : " " }
        return String(cleaned).split(separator: " ").joined(separator: " ")
    }

    /// Crude German singular: drops common plural/inflection endings ("bananen" → "banan", "eier" → "ei").
    public static func stem(_ word: String) -> String {
        var w = word
        for suffix in ["innen", "chen", "en", "er", "n", "e", "s"] where w.count > suffix.count + 2 && w.hasSuffix(suffix) {
            w.removeLast(suffix.count)
            break
        }
        return w
    }

    public static func words(_ text: String) -> [String] {
        normalize(text).split(separator: " ").map(String.init)
    }
}

public enum BarcodeValidator {
    /// EAN-8, UPC-A, EAN-13 and GTIN-14 with a valid check digit.
    public static func isValidGTIN(_ code: String) -> Bool {
        let digits = code.compactMap(\.wholeNumberValue)
        guard digits.count == code.count, [8, 12, 13, 14].contains(digits.count) else { return false }
        let body = digits.dropLast()
        let sum = body.reversed().enumerated().reduce(0) { partial, element in
            partial + element.element * (element.offset % 2 == 0 ? 3 : 1)
        }
        return (10 - sum % 10) % 10 == digits.last
    }
}
