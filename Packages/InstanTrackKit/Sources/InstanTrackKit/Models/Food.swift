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
    /// The bundled library (reference values per 100 g).
    case library
    /// A product from Open Food Facts (label values).
    case openFoodFacts
    /// The AI estimated the values – labelled "geschätzt", always editable.
    case aiEstimate
    /// Entered by the user.
    case custom

    public var label: String {
        switch self {
        case .library: "Richtwert"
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

/// One food in a meal: the food (snapshot) and the amount eaten.
public struct LoggedFood: Codable, Hashable, Sendable, Identifiable {
    public var id: UUID
    public var food: FoodItem
    public var amount: Double
    /// The amount was estimated (photo/voice without a number) – shown as "≈".
    public var amountIsEstimate: Bool
    public var origin: CaptureOrigin

    public init(id: UUID = UUID(), food: FoodItem, amount: Double, amountIsEstimate: Bool = false, origin: CaptureOrigin) {
        self.id = id
        self.food = food
        self.amount = amount
        self.amountIsEstimate = amountIsEstimate
        self.origin = origin
    }

    public var nutrients: Nutrients { food.nutrients(for: amount) }

    /// "150 g", "≈ 1 Stück (120 g)", "330 ml".
    public var amountText: String {
        let unit = food.unit.rawValue
        let base = "\(Int(amount.rounded())) \(unit)"
        if let portion = food.portions.first(where: { abs($0.amount - amount) < 0.5 }) {
            return (amountIsEstimate ? "≈ " : "") + "1 \(portion.name) · \(base)"
        }
        return (amountIsEstimate ? "≈ " : "") + base
    }
}
