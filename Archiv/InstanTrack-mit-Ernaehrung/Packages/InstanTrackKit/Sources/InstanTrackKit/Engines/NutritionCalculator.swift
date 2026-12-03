import Foundation

public struct NutritionTotals: Hashable, Sendable {
    public var calories: Double
    public var protein: Double
    public var carbs: Double
    public var fat: Double
    /// Number of entries where at least one value is unknown. Totals then are a lower bound.
    public var entriesWithUnknownValues: Int
    public var entryCount: Int

    public init(calories: Double = 0, protein: Double = 0, carbs: Double = 0, fat: Double = 0,
                entriesWithUnknownValues: Int = 0, entryCount: Int = 0) {
        self.calories = calories
        self.protein = protein
        self.carbs = carbs
        self.fat = fat
        self.entriesWithUnknownValues = entriesWithUnknownValues
        self.entryCount = entryCount
    }

    public var isComplete: Bool { entriesWithUnknownValues == 0 }
}

public enum NutritionCalculator {
    /// Sums all non-deleted entries that fall on `day` in `calendar`. Unknown values are skipped
    /// and counted, never estimated.
    public static func calculateDailyNutrition(
        entries: [FoodEntry],
        on day: Date,
        calendar: Calendar = .current
    ) -> NutritionTotals {
        var totals = NutritionTotals()
        for entry in entries where entry.deletedAt == nil && calendar.isDate(entry.consumedAt, inSameDayAs: day) {
            totals.entryCount += 1
            totals.calories += entry.calories ?? 0
            totals.protein += entry.protein ?? 0
            totals.carbs += entry.carbs ?? 0
            totals.fat += entry.fat ?? 0
            if !entry.values.isComplete { totals.entriesWithUnknownValues += 1 }
        }
        return totals
    }

    /// Scales per-100 g values to an amount in grams (or ml). Unknown stays unknown.
    public static func values(per100g: NutritionValues, amount: Double) -> NutritionValues {
        let factor = amount / 100
        func scale(_ value: Double?) -> Double? {
            value.map { ($0 * factor * 10).rounded() / 10 }
        }
        return NutritionValues(
            calories: scale(per100g.calories),
            protein: scale(per100g.protein),
            carbs: scale(per100g.carbs),
            fat: scale(per100g.fat)
        )
    }
}
