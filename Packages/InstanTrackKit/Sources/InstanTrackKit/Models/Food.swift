import Foundation

public enum FoodCategory: String, Codable, CaseIterable, Sendable {
    case fruit, vegetable, grain, protein, dairy, fat, snack, drink, dish

    public var title: String {
        switch self {
        case .fruit: "Obst"
        case .vegetable: "Gemüse"
        case .grain: "Getreide & Beilagen"
        case .protein: "Fleisch, Fisch & Eiweiß"
        case .dairy: "Milchprodukte"
        case .fat: "Nüsse & Fette"
        case .snack: "Süßes & Snacks"
        case .drink: "Getränke"
        case .dish: "Gerichte"
        }
    }
}

/// Where the nutrition values of a food come from – always shown to the user.
public enum FoodSource: String, Codable, Sendable {
    /// Our own reference values, for the few foods the table does not have.
    case library
    /// The food table: Bundeslebensmittelschlüssel (BLS), Max Rubner-Institut.
    case table
    /// A product from Open Food Facts (label values).
    case openFoodFacts
    /// The AI estimated the values – labelled "geschätzt", always editable.
    case aiEstimate
    /// Entered by the user.
    case custom

    public var label: String {
        switch self {
        case .library: "Richtwert"
        case .table: "Nährwerttabelle BLS"
        case .openFoodFacts: "Produktangabe"
        case .aiEstimate: "geschätzt"
        case .custom: "eigene Angabe"
        }
    }
}

public enum MeasureUnit: String, Codable, Sendable {
    case gram = "g", milliliter = "ml"
}

/// A named household measure: "Stück" = 120 g, "Glas" = 200 ml.
public struct Portion: Codable, Hashable, Sendable {
    public var name: String
    public var amount: Double

    public init(name: String, amount: Double) {
        self.name = name
        self.amount = amount
    }

    /// "2 Portionen" – names that stay the same ("2 Stück", "2 Becher") are not listed.
    public var plural: String { Self.plurals[name] ?? name }
    private static let plurals = [
        "Portion": "Portionen", "Scheibe": "Scheiben", "Glas": "Gläser", "Schüssel": "Schüsseln", "Tasse": "Tassen", "Flasche": "Flaschen",
        "Dose": "Dosen", "Hälfte": "Hälften", "Filet": "Filets", "Kugel": "Kugeln", "Tafel": "Tafeln", "Schale": "Schalen", "Packung": "Packungen",
        "Tüte": "Tüten", "Pizza": "Pizzen",
    ]
}

/// A food or product with values per 100 g (or 100 ml).
public struct FoodItem: Codable, Hashable, Sendable, Identifiable {
    public var id: String
    public var name: String
    public var brand: String?
    public var barcode: String?
    public var emoji: String
    public var category: FoodCategory
    public var unit: MeasureUnit
    public var per100: Nutrients
    /// The first one is the default portion.
    public var portions: [Portion]
    public var aliases: [String]
    public var source: FoodSource
    public var imageURL: String?

    public init(id: String, name: String, brand: String? = nil, barcode: String? = nil, emoji: String = "🍽️",
                category: FoodCategory = .dish, unit: MeasureUnit = .gram, per100: Nutrients,
                portions: [Portion] = [], aliases: [String] = [], source: FoodSource, imageURL: String? = nil) {
        self.id = id
        self.name = name
        self.brand = brand
        self.barcode = barcode
        self.emoji = emoji
        self.category = category
        self.unit = unit
        self.per100 = per100
        self.portions = portions
        self.aliases = aliases
        self.source = source
        self.imageURL = imageURL
    }

    /// Comes with the app (library or food table), so it never has to be stored extra.
    public var isBundled: Bool { source == .library || source == .table }

    /// Default amount when nothing was said: the first portion, else 100 g/ml.
    public var defaultAmount: Double { portions.first?.amount ?? 100 }

    public func nutrients(for amount: Double) -> Nutrients { per100.scaled(by: amount / 100) }

    /// The portion whose name matches a spoken unit ("scheibe", "gläser" → "Glas").
    public func portion(named word: String) -> Portion? {
        let key = TextNormalizer.stem(TextNormalizer.normalize(word))
        return portions.first { TextNormalizer.stem(TextNormalizer.normalize($0.name)) == key }
    }
}

/// How an entry got into the app.
public enum CaptureOrigin: String, Codable, Sendable {
    case photo, barcode, voice, search, manual
}

/// What the photo AI said about an amount – kept next to the amount you logged, so corrections can be learned from.
public struct AmountEstimate: Codable, Hashable, Sendable {
    public var grams: Double
    /// Only when the photo leaves a lot of room ("100–220 g").
    public var low: Double?
    public var high: Double?

    public init(grams: Double, low: Double? = nil, high: Double? = nil) {
        self.grams = grams
        self.low = low
        self.high = high
    }
}

/// One food in a meal: the food (snapshot) and the amount eaten.
public struct LoggedFood: Codable, Hashable, Sendable, Identifiable {
    public var id: UUID
    public var food: FoodItem
    public var amount: Double
    /// The amount was estimated (photo/voice without a number) – shown as "≈".
    public var amountIsEstimate: Bool
    public var origin: CaptureOrigin
    public var estimate: AmountEstimate?

    public init(id: UUID = UUID(), food: FoodItem, amount: Double, amountIsEstimate: Bool = false, origin: CaptureOrigin,
                estimate: AmountEstimate? = nil) {
        self.id = id
        self.food = food
        self.amount = amount
        self.amountIsEstimate = amountIsEstimate
        self.origin = origin
        self.estimate = estimate
    }

    public var nutrients: Nutrients { food.nutrients(for: amount) }

    /// The amount is a guess with a lot of room – worth a look.
    public var isUnsure: Bool { amountIsEstimate && estimate?.low != nil && estimate?.high != nil }

    /// "150 g", "≈ 1 Stück (120 g)", "330 ml", "≈ 150 g (100–220)" when the photo leaves room.
    public var amountText: String {
        let unit = food.unit.rawValue
        let base = "\(Int(amount.rounded())) \(unit)"
        if isUnsure, let low = estimate?.low, let high = estimate?.high { return "≈ \(base) (\(Int(low.rounded()))–\(Int(high.rounded())))" }
        if food.source != .aiEstimate, let portion = food.portions.first(where: { abs($0.amount - amount) < 0.5 }) {
            return (amountIsEstimate ? "≈ " : "") + "1 \(portion.name) · \(base)"
        }
        return (amountIsEstimate ? "≈ " : "") + base
    }
}

extension FoodItem {
    /// Your own food, or a food with your own values (`base`: keeps its look, portions and barcode). It always has the same id, so
    /// changing it again replaces it. Unknown values stay `nil`.
    public static func own(name: String, per100: Nutrients = Nutrients(), base: FoodItem? = nil) -> FoodItem {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        var food = base ?? FoodItem(id: "", name: "", per100: per100, source: .custom)
        food.name = trimmed.prefix(1).uppercased() + trimmed.dropFirst()
        food.id = "own:" + (food.barcode ?? TextNormalizer.normalize(trimmed))
        food.per100 = per100
        food.source = .custom
        return food
    }
}
