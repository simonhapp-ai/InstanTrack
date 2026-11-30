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

/// Last-7-days / this-week numbers for Home, Plan and Fortschritt.
@MainActor
struct WeekStats {
    struct Day: Identifiable, Hashable {
        var id: Date { date }
        var date: Date
        var volume: Double
        var sets: Int
    }

    /// Weekdays (1 = Mo … 7 = So) of the current calendar week with a finished workout.
    var completedWeekdays: Set<Int>
    var sessionsThisWeek: Int
    /// Rolling last 7 days, oldest first.
    var days: [Day]
    var setsByMuscle: [MuscleGroup: Int]
    var volumeLast7: Double
    var volumePrevious7: Double
    var lastTrained: [MuscleGroup: Date]

    var volumeTrend: Double? {
        guard volumePrevious7 > 0 else { return nil }
        return (volumeLast7 - volumePrevious7) / volumePrevious7
    }

    static func compute(repository: WorkoutRepository, catalog: ExerciseCatalog, now: Date = .now,
                        calendar: Calendar = .current) -> WeekStats {
        let today = calendar.startOfDay(for: now)
        let start7 = calendar.date(byAdding: .day, value: -6, to: today) ?? today
        let start14 = calendar.date(byAdding: .day, value: -13, to: today) ?? today
        let weekStart = calendar.date(byAdding: .day, value: -(TrainingPlan.weekday(of: now, calendar: calendar) - 1), to: today) ?? today

        var completed = Set<Int>()
        var sessions = 0
        var volumeByDay: [Date: Double] = [:]
        var setsByDay: [Date: Int] = [:]
        var setsByMuscle: [MuscleGroup: Int] = [:]
        var lastTrained: [MuscleGroup: Date] = [:]
        var last7 = 0.0, previous7 = 0.0

        for session in repository.completedWorkouts() {
            let day = calendar.startOfDay(for: session.startedAt)
            let items = repository.performances(for: session).filter { !$0.sets.isEmpty }
            guard !items.isEmpty else { continue }
            if day >= weekStart {
                completed.insert(TrainingPlan.weekday(of: session.startedAt, calendar: calendar))
                sessions += 1
            }
            for item in items {
                guard let exercise = catalog.exercise(id: item.entry.resolvedExerciseId) else { continue }
                let volume = WorkoutMath.calculateVolume(item.sets.map(\.asLoggedSet), loadType: exercise.loadType)
                lastTrained[exercise.muscleGroup] = max(lastTrained[exercise.muscleGroup] ?? .distantPast, session.startedAt)
                if day >= start7 {
                    volumeByDay[day, default: 0] += volume
                    setsByDay[day, default: 0] += item.sets.count
                    setsByMuscle[exercise.muscleGroup, default: 0] += item.sets.count
                    last7 += volume
                } else if day >= start14 {
                    previous7 += volume
                }
            }
        }
        let days = (0..<7).compactMap { offset -> Day? in
            guard let date = calendar.date(byAdding: .day, value: offset, to: start7) else { return nil }
            return Day(date: date, volume: volumeByDay[date] ?? 0, sets: setsByDay[date] ?? 0)
        }
        return WeekStats(completedWeekdays: completed, sessionsThisWeek: sessions, days: days, setsByMuscle: setsByMuscle,
                         volumeLast7: last7, volumePrevious7: previous7, lastTrained: lastTrained)
    }
}
