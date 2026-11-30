import Foundation

/// Plain workout arithmetic. Definitions:
/// - Set volume = logged weight × reps (× 2 for per-hand loads, i.e. total load moved).
/// - Workout / exercise volume = sum of set volumes.
/// - Estimated 1RM = Epley: weight × (1 + reps / 30). Always an estimate.
public enum WorkoutMath {
    public static func calculateVolume(_ sets: [LoggedSet], loadType: LoadType = .total) -> Double {
        let multiplier = loadType == .perHand ? 2.0 : 1.0
        return sets.reduce(0) { $0 + $1.weight * Double($1.reps) * multiplier }
    }

    public static func estimatedOneRepMax(weight: Double, reps: Int) -> Double {
        guard weight > 0, reps > 0 else { return 0 }
        if reps == 1 { return weight }
        return weight * (1 + Double(reps) / 30)
    }

    public static func totalReps(_ sets: [LoggedSet]) -> Int {
        sets.reduce(0) { $0 + $1.reps }
    }

    /// Rounds down to the nearest multiple of `step` (conservative starting weights).
    public static func roundDown(_ value: Double, step: Double) -> Double {
        guard step > 0 else { return value }
        let rounded = (value / step + 1e-9).rounded(.down) * step
        return (rounded * 1000).rounded() / 1000
    }

    /// Rounds to the nearest multiple of `step`.
    public static func roundNearest(_ value: Double, step: Double) -> Double {
        guard step > 0 else { return value }
        let rounded = (value / step).rounded() * step
        return (rounded * 1000).rounded() / 1000
    }
}

/// Compact, user-facing description of a set such as "82.5 × 10".
public enum SetFormatter {
    public static func weight(_ kg: Double, unit: WeightUnit = .kg) -> String {
        let value = unit.fromKilograms(kg)
        let rounded = unit == .kg ? (value * 100).rounded() / 100 : (value * 2).rounded() / 2
        if rounded == rounded.rounded() { return String(Int(rounded)) }
        var text = String(format: "%.2f", rounded)
        while text.hasSuffix("0") { text.removeLast() }
        if text.hasSuffix(".") { text.removeLast() }
        // The UI is German: decimal comma ("82,5"). All input parsers accept both.
        return text.replacingOccurrences(of: ".", with: ",")
    }

    public static func set(_ set: LoggedSet, exercise: ExerciseDefinition? = nil, unit: WeightUnit = .kg) -> String {
        let reps = exercise?.unitType == .duration ? "\(set.reps) s" : "\(set.reps)"
        if let exercise, !exercise.usesWeight || (exercise.loadType == .bodyweight && set.weight == 0) {
            return exercise.unitType == .duration ? reps : "\(set.reps) Wdh."
        }
        return "\(weight(set.weight, unit: unit)) × \(reps)"
    }
}
