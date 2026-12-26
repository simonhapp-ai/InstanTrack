import Foundation
import InstanTrackKit

/// What an AI saw/heard: a food name, an amount and – only as a last resort – an estimate per 100 g.
nonisolated struct RecognizedFood: Sendable, Hashable {
    var name: String
    var grams: Double
    var kcalPer100: Double?
    var proteinPer100: Double?
    var carbsPer100: Double?
    var fatPer100: Double?
    /// Realistic range of the amount, when the photo leaves room.
    var low: Double?
    var high: Double?
    /// false = only suspected (hidden oil, unclear item): offered, not put on the plate.
    var isSure = true
}

nonisolated enum FoodAIError: Error { case nothingFound }

extension RecognizedFood {
    /// A whole day told in one go has more parts than a plate.
    static let maxFoods = 30

    /// Drops nonsense: empty names, impossible amounts and values (no invented data reaches the log).
    static func validated(_ foods: [RecognizedFood]) throws -> [RecognizedFood] {
        let result = foods.prefix(maxFoods).compactMap { food -> RecognizedFood? in
            let name = food.name.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !name.isEmpty, name.count <= 60, food.grams > 0, food.grams <= 3000 else { return nil }
            func plausible(_ value: Double?, max: Double) -> Double? { value.flatMap { $0 >= 0 && $0 <= max ? $0 : nil } }
            return RecognizedFood(name: name, grams: food.grams.rounded(),
                                  kcalPer100: plausible(food.kcalPer100, max: 900), proteinPer100: plausible(food.proteinPer100, max: 100),
                                  carbsPer100: plausible(food.carbsPer100, max: 100), fatPer100: plausible(food.fatPer100, max: 100),
                                  low: food.low, high: food.high, isSure: food.isSure)
        }
        guard !result.isEmpty else { throw FoodAIError.nothingFound }
        return result
    }
}

/// Turns AI/parser output into log entries. The AI says what and how much; the values come from the library and the food table
/// (`FoodLibrary.identify`) whenever they know exactly this food. A loose match ("Nudeln mit Linsen-Bolo" → "Nudeln") is only
/// better than nothing, so it counts when the AI gave no energy.
enum FoodResolver {
    /// With a `learner` your corrections and usual amounts adjust the AI's guess. An amount that was said ("300 Gramm": no
    /// range) is taken as said.
    static func resolve(_ recognized: [RecognizedFood], known: [FoodItem], origin: CaptureOrigin, learner: PortionLearner? = nil) -> [LoggedFood] {
        func entry(_ item: FoodItem, _ food: RecognizedFood) -> LoggedFood {
            let wasSaid = origin == .voice && (food.low == nil || food.low == food.high)
            guard let learner, !wasSaid else { return LoggedFood(food: item, amount: food.grams, amountIsEstimate: true, origin: origin) }
            var entry = learner.entry(for: item, grams: food.grams, low: food.low, high: food.high)
            entry.origin = origin
            return entry
        }
        return recognized.map { food in
            let own = Nutrients(kcal: food.kcalPer100, protein: food.proteinPer100, carbs: food.carbsPer100, fat: food.fatPer100)
            if let match = FoodLibrary.identify(food.name, estimate: own, known: known)
                ?? (food.kcalPer100 == nil ? FoodLibrary.bestMatch(food.name, in: FoodLibrary.foods + known) : nil) {
                return entry(match, food)
            }
            let estimate = FoodItem(id: "ai:\(TextNormalizer.normalize(food.name))", name: food.name.prefix(1).uppercased() + food.name.dropFirst(),
                                    emoji: "🍽️", category: .dish,
                                    per100: own,
                                    portions: [Portion(name: "Portion", amount: food.grams)], source: .aiEstimate)
            return entry(estimate, food)
        }
    }

    /// On-device parser result → entries (only understood pieces).
    static func resolve(_ parsed: [ParsedFood], origin: CaptureOrigin) -> [LoggedFood] {
        parsed.compactMap { piece in
            guard let food = piece.food else { return nil }
            return LoggedFood(food: food, amount: piece.amount ?? food.defaultAmount, amountIsEstimate: piece.amountIsEstimate, origin: origin)
        }
    }
}
