import Foundation

/// Macro values. `nil` means "unknown" – never guessed.
public struct NutritionValues: Codable, Hashable, Sendable {
    public var calories: Double?
    public var protein: Double?
    public var carbs: Double?
    public var fat: Double?

    public init(calories: Double? = nil, protein: Double? = nil, carbs: Double? = nil, fat: Double? = nil) {
        self.calories = calories
        self.protein = protein
        self.carbs = carbs
        self.fat = fat
    }

    public var isComplete: Bool { calories != nil && protein != nil && carbs != nil && fat != nil }
    public var hasAnyValue: Bool { calories != nil || protein != nil || carbs != nil || fat != nil }
}

public enum FoodSource: String, Codable, Sendable, Hashable {
    case openFoodFacts = "open_food_facts"
    case manual
    case quickAdd = "quick_add"
}

public struct FoodProduct: Codable, Hashable, Sendable, Identifiable {
    public var id: UUID
    public var userId: UUID?
    public var barcode: String?
    public var name: String
    public var brand: String?
    public var caloriesPer100g: Double?
    public var proteinPer100g: Double?
    public var carbsPer100g: Double?
    public var fatPer100g: Double?
    /// Free text as provided by the source, e.g. "30 g".
    public var servingSize: String?
    /// Grams per serving if it could be parsed from `servingSize`.
    public var servingGrams: Double?
    public var source: FoodSource
    public var imageURL: String?
    public var createdAt: Date
    public var updatedAt: Date
    public var deletedAt: Date?

    public init(
        id: UUID = UUID(), userId: UUID?, barcode: String? = nil, name: String, brand: String? = nil,
        per100g: NutritionValues, servingSize: String? = nil, servingGrams: Double? = nil,
        source: FoodSource, imageURL: String? = nil,
        createdAt: Date = .now, updatedAt: Date? = nil, deletedAt: Date? = nil
    ) {
        self.id = id
        self.userId = userId
        self.barcode = barcode
        self.name = name
        self.brand = brand
        self.caloriesPer100g = per100g.calories
        self.proteinPer100g = per100g.protein
        self.carbsPer100g = per100g.carbs
        self.fatPer100g = per100g.fat
        self.servingSize = servingSize
        self.servingGrams = servingGrams ?? servingSize.flatMap(Self.parseGrams)
        self.source = source
        self.imageURL = imageURL
        self.createdAt = createdAt
        self.updatedAt = updatedAt ?? createdAt
        self.deletedAt = deletedAt
    }

    public var per100g: NutritionValues {
        get { NutritionValues(calories: caloriesPer100g, protein: proteinPer100g, carbs: carbsPer100g, fat: fatPer100g) }
        set {
            caloriesPer100g = newValue.calories
            proteinPer100g = newValue.protein
            carbsPer100g = newValue.carbs
            fatPer100g = newValue.fat
        }
    }

    /// Parses strings like "30 g", "30g (1 scoop)", "250 ml" into grams/millilitres.
    public static func parseGrams(_ text: String) -> Double? {
        let pattern = /(\d+(?:[.,]\d+)?)\s*(g|gr|ml)\b/
        guard let match = text.lowercased().firstMatch(of: pattern) else { return nil }
        return Double(match.1.replacingOccurrences(of: ",", with: "."))
    }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case id, barcode, name, brand, source
        case userId = "user_id"
        case caloriesPer100g = "calories_per_100g"
        case proteinPer100g = "protein_per_100g"
        case carbsPer100g = "carbs_per_100g"
        case fatPer100g = "fat_per_100g"
        case servingSize = "serving_size"
        case servingGrams = "serving_grams"
        case imageURL = "image_url"
        case createdAt = "created_at"
        case updatedAt = "updated_at"
        case deletedAt = "deleted_at"
    }
}

public struct FoodEntry: Codable, Hashable, Sendable, Identifiable {
    public var id: UUID
    public var userId: UUID
    public var foodProductId: UUID?
    public var name: String
    public var amount: Double
    public var unit: String
    public var calories: Double?
    public var protein: Double?
    public var carbs: Double?
    public var fat: Double?
    public var consumedAt: Date
    public var createdAt: Date
    public var updatedAt: Date
    public var deletedAt: Date?

    public init(
        id: UUID = UUID(), userId: UUID, foodProductId: UUID? = nil, name: String, amount: Double, unit: String,
        values: NutritionValues, consumedAt: Date, createdAt: Date? = nil, updatedAt: Date? = nil,
        deletedAt: Date? = nil
    ) {
        self.id = id
        self.userId = userId
        self.foodProductId = foodProductId
        self.name = name
        self.amount = amount
        self.unit = unit
        self.calories = values.calories
        self.protein = values.protein
        self.carbs = values.carbs
        self.fat = values.fat
        self.consumedAt = consumedAt
        self.createdAt = createdAt ?? consumedAt
        self.updatedAt = updatedAt ?? consumedAt
        self.deletedAt = deletedAt
    }

    public var values: NutritionValues {
        NutritionValues(calories: calories, protein: protein, carbs: carbs, fat: fat)
    }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case id, name, amount, unit, calories, protein, carbs, fat
        case userId = "user_id"
        case foodProductId = "food_product_id"
        case consumedAt = "consumed_at"
        case createdAt = "created_at"
        case updatedAt = "updated_at"
        case deletedAt = "deleted_at"
    }
}
