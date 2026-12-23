import Foundation

/// Learns portions from the diary, on the phone and without any AI training: what you corrected after a photo and what
/// you usually log. Nothing is stored extra – a deleted meal is forgotten here too.
public struct PortionLearner: Sendable {
    /// Exact amounts per food, oldest first.
    private var amounts: [String: [Double]] = [:]
    /// log(your amount / the AI's amount) per food, oldest first.
    private var corrections: [String: [Double]] = [:]
    /// Habits change: only the last entries count.
    private static let memory = 5
    /// From here on a range says "I cannot really see it".
    static let wideRange = 1.8

    /// `history`: all logged foods, oldest first.
    public init(history: [LoggedFood] = []) {
        for item in history where !item.amountIsEstimate && item.amount > 0 {
            amounts[item.food.id, default: []].append(item.amount)
            if let guess = item.estimate?.grams, guess > 0 { corrections[item.food.id, default: []].append(log(item.amount / guess)) }
        }
    }

    /// What you usually have of this food (middle of the last entries), once you logged it twice.
    public func usualAmount(of food: FoodItem) -> Double? {
        guard let last = amounts[food.id]?.suffix(Self.memory).sorted(), last.count >= 2 else { return nil }
        return last.count.isMultiple(of: 2) ? (last[last.count / 2 - 1] + last[last.count / 2]) / 2 : last[last.count / 2]
    }

    /// How much more or less than the AI says you really have. Careful: one correction counts half, more count more.
    public func factor(for food: FoodItem) -> Double {
        let last = corrections[food.id]?.suffix(Self.memory) ?? []
        return min(2, max(0.5, exp(last.reduce(0, +) / Double(last.count + 1))))
    }

    /// The photo's amount → the entry. Priority: your corrections → (amount hard to see) your usual amount → the usual
    /// portion → the AI's middle. A usual amount only counts inside the range that the photo allows.
    public func entry(for food: FoodItem, grams: Double, low: Double?, high: Double?) -> LoggedFood {
        let factor = factor(for: food)
        var amount = grams * factor
        var estimate = AmountEstimate(grams: grams)
        if let low, let high, low > 0, low <= grams, high >= grams, high / low >= Self.wideRange {
            estimate.low = low * factor
            estimate.high = high * factor
            if corrections[food.id] == nil,
               let usual = [usualAmount(of: food), food.portions.first?.amount].compactMap({ $0 }).first(where: { (low...high).contains($0) }) {
                amount = usual
            }
        }
        return LoggedFood(food: food, amount: max(1, amount.rounded()), amountIsEstimate: true, origin: .photo, estimate: estimate)
    }
}
