import Foundation

public struct MicroValue: Hashable, Sendable, Identifiable {
    public var nutrient: Micronutrient
    public var amount: Double
    /// Share of the daily reference (0.25 = 25 %).
    public var fraction: Double

    public var id: Micronutrient { nutrient }

    /// "12 mg", "0,8 µg", "4,5 g"
    public var amountText: String {
        let value: String
        if amount >= 100 { value = String(Int(amount.rounded())) }
        else if amount >= 10 { value = String(format: "%.0f", amount) }
        else { value = String(format: "%.1f", amount).replacingOccurrences(of: ".", with: ",") }
        return "\(value) \(nutrient.unit.rawValue)"
    }
}

/// Picks the micronutrients that matter most in a meal: highest share of the daily reference first.
public enum MicroRanking {
    public static func all(_ nutrients: Nutrients) -> [MicroValue] {
        nutrients.micros.compactMap { nutrient, amount in
            guard amount > 0 else { return nil }
            return MicroValue(nutrient: nutrient, amount: amount, fraction: amount / nutrient.reference)
        }
        .sorted { $0.fraction != $1.fraction ? $0.fraction > $1.fraction : $0.nutrient.rawValue < $1.nutrient.rawValue }
    }

    public static func top(_ nutrients: Nutrients, count: Int = 5) -> [MicroValue] {
        Array(all(nutrients).prefix(count))
    }
}
