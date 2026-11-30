import Foundation
import InstanTrackKit

/// Read-side helpers for history screens. Everything is derived automatically –
/// the user never organises data themselves.
@MainActor
enum WorkoutInsights {
    static func summary(
        for session: WorkoutSession,
        repository: WorkoutRepository,
        catalog: ExerciseCatalog,
        history: [ExercisePerformance],
        unit: WeightUnit
    ) -> WorkoutSummary {
        let performed: [(exercise: ExerciseDefinition, performance: ExercisePerformance)] =
            repository.performances(for: session).compactMap { item in
                guard let exercise = catalog.exercise(id: item.entry.resolvedExerciseId) else { return nil }
                return (exercise, ExercisePerformance(workoutId: session.id, workoutExerciseId: item.entry.id,
                                                      exerciseId: exercise.id, date: session.startedAt,
                                                      sets: item.sets.map(\.asLoggedSet)))
            }
        return WorkoutSummaryBuilder.build(session: session, performed: performed, history: history, unit: unit,
                                           now: session.endedAt ?? .now)
    }

    /// The most recent improvement across the last few workouts, for the home screen.
    static func latestImprovement(
        repository: WorkoutRepository,
        catalog: ExerciseCatalog,
        history: [ExercisePerformance],
        unit: WeightUnit
    ) -> ExerciseProgressLine? {
        for session in repository.completedWorkouts().prefix(5) {
            let summary = summary(for: session, repository: repository, catalog: catalog, history: history, unit: unit)
            if let improvement = summary.improvements.first { return improvement }
        }
        return nil
    }

    /// Exercises the user has trained, most frequent first.
    static func trainedExercises(history: [ExercisePerformance], catalog: ExerciseCatalog) -> [ExerciseDefinition] {
        HistoryEngine.usageStats(history)
            .sorted { $0.value.sessionCount != $1.value.sessionCount ? $0.value.sessionCount > $1.value.sessionCount : $0.value.lastUsed > $1.value.lastUsed }
            .compactMap { catalog.exercise(id: $0.key) }
    }
}
