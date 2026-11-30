import Foundation

public struct ProgressionSuggestion: Hashable, Sendable {
    public enum Reason: String, Hashable, Sendable {
        /// Target reps were reached last time → small weight increase.
        case increaseWeight
        /// Target reps not reached → same weight, one more rep.
        case addRep
        /// Assisted exercise → less assistance.
        case reduceAssistance
        /// Duration exercise → a few more seconds.
        case addTime
    }

    public var weight: Double
    public var reps: Int
    public var repRange: ClosedRange<Int>
    public var reason: Reason

    public init(weight: Double, reps: Int, repRange: ClosedRange<Int>, reason: Reason) {
        self.weight = weight
        self.reps = reps
        self.repRange = repRange
        self.reason = reason
    }

    public func text(unit: WeightUnit = .kg, exercise: ExerciseDefinition? = nil) -> String {
        if exercise?.unitType == .duration { return "\(reps) s" }
        let range = repRange.lowerBound == repRange.upperBound
            ? "\(repRange.upperBound)" : "\(repRange.lowerBound)–\(repRange.upperBound)"
        if let exercise, exercise.loadType == .bodyweight, weight == 0 { return "\(range) Wdh." }
        return "\(SetFormatter.weight(weight, unit: unit)) × \(range)"
    }
}

/// Simple, transparent progression rules. The user can always override.
///
/// Rule: if the top set of last time reached the target reps, suggest a small
/// weight increase (the exercise's increment: 2.5 kg for big lifts, 1–2 kg for
/// small ones, 5 kg for leg press/deadlift). Otherwise keep the weight and aim
/// for one more rep.
public enum ProgressionEngine {
    public static func suggestNextWeight(
        lastSets: [LoggedSet],
        exercise: ExerciseDefinition,
        targetReps: Int? = nil
    ) -> ProgressionSuggestion? {
        let performance = ExercisePerformance(workoutId: UUID(), exerciseId: exercise.id, date: .now, sets: lastSets)
        guard let top = performance.topSet else { return nil }
        let target = targetReps ?? exercise.targetReps
        let range = exercise.repRange

        if exercise.unitType == .duration {
            return ProgressionSuggestion(weight: top.weight, reps: top.reps + 5, repRange: range, reason: .addTime)
        }

        let reachedTarget = top.reps >= target
        if reachedTarget {
            switch exercise.loadType {
            case .assistance:
                let weight = max(0, top.weight - exercise.incrementKg)
                return ProgressionSuggestion(weight: weight, reps: target, repRange: range, reason: .reduceAssistance)
            case .bodyweight where top.weight == 0:
                return ProgressionSuggestion(weight: 0, reps: top.reps + 1, repRange: range, reason: .addRep)
            default:
                let weight = top.weight + exercise.incrementKg
                return ProgressionSuggestion(weight: weight, reps: target, repRange: range, reason: .increaseWeight)
            }
        }

        return ProgressionSuggestion(
            weight: top.weight,
            reps: min(top.reps + 1, target),
            repRange: range,
            reason: .addRep
        )
    }

    /// The draft for the next set inside the same workout: repeat what was just done.
    /// If the set was far above the target, nudge the weight up by one increment.
    public static func nextSetDraft(after completed: LoggedSet, exercise: ExerciseDefinition) -> LoggedSet {
        var next = completed
        next.setNumber = completed.setNumber + 1
        if exercise.unitType == .weightReps,
           exercise.loadType != .assistance,
           completed.reps >= exercise.targetReps + 3 {
            next.weight = completed.weight + exercise.incrementKg
            next.reps = exercise.targetReps
        }
        return next
    }
}
