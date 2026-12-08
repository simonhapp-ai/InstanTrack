import Foundation

/// Vitamins, minerals and fibre with their unit and the EU reference intake
/// (NRV, Regulation (EU) 1169/2011 Annex XIII; fibre: DGE 30 g).
public enum Micronutrient: String, Codable, CaseIterable, Hashable, Sendable, CodingKeyRepresentable {
    case fiber
    case vitaminA, vitaminC, vitaminD, vitaminE, vitaminK
    case vitaminB1, vitaminB2, niacin, vitaminB6, folate, vitaminB12
    case potassium, calcium, magnesium, iron, zinc, phosphorus, selenium, iodine

    public enum Unit: String, Sendable { case gram = "g", milligram = "mg", microgram = "µg" }

    public var unit: Unit {
        switch self {
        case .fiber: .gram
        case .vitaminA, .vitaminD, .vitaminK, .folate, .vitaminB12, .selenium, .iodine: .microgram
        default: .milligram
        }
    }

    /// Daily reference amount in `unit`.
    public var reference: Double {
        switch self {
        case .fiber: 30
        case .vitaminA: 800
        case .vitaminC: 80
        case .vitaminD: 5
        case .vitaminE: 12
        case .vitaminK: 75
        case .vitaminB1: 1.1
        case .vitaminB2: 1.4
        case .niacin: 16
        case .vitaminB6: 1.4
        case .folate: 200
        case .vitaminB12: 2.5
        case .potassium: 2000
        case .calcium: 800
        case .magnesium: 375
        case .iron: 14
        case .zinc: 10
        case .phosphorus: 700
        case .selenium: 55
        case .iodine: 150
        }
    }

    public var title: String {
        switch self {
        case .fiber: "Ballaststoffe"
        case .vitaminA: "Vitamin A"
        case .vitaminC: "Vitamin C"
        case .vitaminD: "Vitamin D"
        case .vitaminE: "Vitamin E"
        case .vitaminK: "Vitamin K"
        case .vitaminB1: "Vitamin B1"
        case .vitaminB2: "Vitamin B2"
        case .niacin: "Niacin"
        case .vitaminB6: "Vitamin B6"
        case .folate: "Folat"
        case .vitaminB12: "Vitamin B12"
        case .potassium: "Kalium"
        case .calcium: "Calcium"
        case .magnesium: "Magnesium"
        case .iron: "Eisen"
        case .zinc: "Zink"
        case .phosphorus: "Phosphor"
        case .selenium: "Selen"
        case .iodine: "Jod"
        }
    }

    public var isVitamin: Bool {
        switch self {
        case .vitaminA, .vitaminC, .vitaminD, .vitaminE, .vitaminK, .vitaminB1, .vitaminB2, .niacin, .vitaminB6, .folate, .vitaminB12: true
        default: false
        }
    }
}

/// Nutrition of an amount of food. `nil` means unknown – never 0 by guess.
public struct Nutrients: Codable, Hashable, Sendable {
    public var kcal: Double?
    public var protein: Double?
    public var carbs: Double?
    public var fat: Double?
    public var sugar: Double?
    public var saturatedFat: Double?
    public var salt: Double?
    /// Fibre and micronutrients, in `Micronutrient.unit`.
    public var micros: [Micronutrient: Double]

    public init(kcal: Double? = nil, protein: Double? = nil, carbs: Double? = nil, fat: Double? = nil,
                sugar: Double? = nil, saturatedFat: Double? = nil, salt: Double? = nil,
                micros: [Micronutrient: Double] = [:]) {
        self.kcal = kcal
        self.protein = protein
        self.carbs = carbs
        self.fat = fat
        self.sugar = sugar
        self.saturatedFat = saturatedFat
        self.salt = salt
        self.micros = micros
    }

    public static let zero = Nutrients(kcal: 0, protein: 0, carbs: 0, fat: 0)

    public var fiber: Double? { micros[.fiber] }

    /// Calories, protein, carbs and fat are all known.
    public var hasCoreValues: Bool { kcal != nil && protein != nil && carbs != nil && fat != nil }

    /// The same nutrients for `factor` times the amount (per 100 g → 250 g: factor 2.5).
    public func scaled(by factor: Double) -> Nutrients {
        Nutrients(kcal: kcal.map { $0 * factor }, protein: protein.map { $0 * factor },
                  carbs: carbs.map { $0 * factor }, fat: fat.map { $0 * factor },
                  sugar: sugar.map { $0 * factor }, saturatedFat: saturatedFat.map { $0 * factor },
                  salt: salt.map { $0 * factor }, micros: micros.mapValues { $0 * factor })
    }

    /// Sum of known values. A value stays `nil` only when no part knows it.
    public static func + (lhs: Nutrients, rhs: Nutrients) -> Nutrients {
        func add(_ a: Double?, _ b: Double?) -> Double? {
            switch (a, b) {
            case (nil, nil): nil
            default: (a ?? 0) + (b ?? 0)
            }
        }
        return Nutrients(kcal: add(lhs.kcal, rhs.kcal), protein: add(lhs.protein, rhs.protein),
                         carbs: add(lhs.carbs, rhs.carbs), fat: add(lhs.fat, rhs.fat),
                         sugar: add(lhs.sugar, rhs.sugar), saturatedFat: add(lhs.saturatedFat, rhs.saturatedFat),
                         salt: add(lhs.salt, rhs.salt),
                         micros: lhs.micros.merging(rhs.micros, uniquingKeysWith: +))
    }

    public static func sum<S: Sequence>(_ parts: S) -> Nutrients where S.Element == Nutrients {
        parts.reduce(Nutrients(), +)
    }
}
