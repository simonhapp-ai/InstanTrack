import Foundation

/// Where the calories of a meal come from. The whole meal is 100 %, every part is its share: protein and carbs 4 kcal/g, fat 9 kcal/g,
/// the rest is "other" (alcohol, fibre …).
public struct EnergySplit: Hashable, Sendable {
    public enum Part: Hashable, Sendable, CaseIterable { case protein, carbs, fat, other }

    public struct Share: Hashable, Sendable {
        public let part: Part
        /// nil = unknown, or "other" (known as energy only).
        public let grams: Double?
        /// 0…1 of the meal's energy.
        public let fraction: Double
        /// Whole percent; all parts together are exactly 100.
        public let percent: Int
    }

    public let shares: [Share]
    /// At least one of the three is unknown: then the rest is "unknown", not "other".
    public let isIncomplete: Bool

    /// A smaller rest is only rounding on the label.
    static let smallestRest = 0.05

    /// nil = nothing to divide (no energy or no macro known).
    public init?(kcal: Double?, protein: Double?, carbs: Double?, fat: Double?) {
        guard protein != nil || carbs != nil || fat != nil else { return nil }
        let macros: [(Part, Double?, Double)] = [(.protein, protein, 4), (.carbs, carbs, 4), (.fat, fat, 9)]
        let known = macros.reduce(0) { $0 + max(0, $1.1 ?? 0) * $1.2 }
        let rest = (kcal ?? 0) - known
        let hasRest = rest > 0 && rest >= Self.smallestRest * (kcal ?? 0)
        let total = known + (hasRest ? rest : 0)
        guard total > 0 else { return nil }
        isIncomplete = protein == nil || carbs == nil || fat == nil

        var parts: [(part: Part, grams: Double?, fraction: Double)] = macros.map { ($0.0, $0.1, max(0, $0.1 ?? 0) * $0.2 / total) }
        if hasRest { parts.append((.other, nil, rest / total)) }
        // Largest remainder, so the numbers add up to 100.
        var percents = parts.map { Int($0.fraction * 100) }
        let order = parts.indices.sorted { a, b in
            let (x, y) = (parts[a].fraction * 100 - Double(percents[a]), parts[b].fraction * 100 - Double(percents[b]))
            return x == y ? a < b : x > y
        }
        for index in order.prefix(max(0, 100 - percents.reduce(0, +))) { percents[index] += 1 }
        shares = zip(parts, percents).map { Share(part: $0.part, grams: $0.grams, fraction: $0.fraction, percent: $1) }
    }

    public init?(_ nutrients: Nutrients) {
        self.init(kcal: nutrients.kcal, protein: nutrients.protein, carbs: nutrients.carbs, fat: nutrients.fat)
    }
}
