import Foundation
import Observation
import InstanTrackKit

/// Today's (and any day's) calorie and macro goal, derived from the desired body weight plus the
/// day's movement: steps (Apple Health, or entered by hand) and logged training.
///
/// Privacy: Health steps stay in memory; manual steps/activity are stored on this device only
/// (UserDefaults) – never synced, never in analytics.
@MainActor
@Observable
final class EnergyService {
    enum StepsSource { case health, manual }

    /// The goal shown in the app: computed, or the user's own numbers if set in the profile.
    struct Goal: Equatable {
        var targets: EnergyTargets
        var calories: Int
        var protein: Int
        var carbs: Int
        var fat: Int
        var isManual: Bool
    }

    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let keyPrefix: String
    private(set) var healthSteps: [Date: Double] = [:]
    /// Bumped on manual changes so views refresh.
    private(set) var revision = 0

    init(userId: UUID, defaults: UserDefaults) {
        self.defaults = defaults
        self.keyPrefix = "energy.\(userId.uuidString)."
    }

    // MARK: Steps + activity

    func refreshHealthSteps(from health: HealthDataService, days: Int = 62) async {
        guard health.hasRequestedAuthorization else { return }
        let calendar = Calendar.current
        var result: [Date: Double] = [:]
        for day in await health.dailySteps(days: days) { result[calendar.startOfDay(for: day.date)] = day.steps }
        if let today = await health.todaySteps() { result[calendar.startOfDay(for: .now)] = today }
        healthSteps = result
    }

    func steps(on day: Date) -> (value: Double, source: StepsSource)? {
        let start = Calendar.current.startOfDay(for: day)
        if let manual = defaults.object(forKey: key("steps", start)) as? Double { return (manual, .manual) }
        if let health = healthSteps[start] { return (health, .health) }
        return nil
    }

    func setManualSteps(_ steps: Double?, on day: Date = .now) {
        let start = Calendar.current.startOfDay(for: day)
        if let steps { defaults.set(max(0, min(steps, 100_000)), forKey: key("steps", start)) } else { defaults.removeObject(forKey: key("steps", start)) }
        revision += 1
    }

    /// Extra activity outside the app's strength workouts (cycling, running …) in minutes.
    func extraMinutes(on day: Date) -> Double {
        defaults.double(forKey: key("extra", Calendar.current.startOfDay(for: day)))
    }

    func setExtraMinutes(_ minutes: Double, on day: Date = .now) {
        defaults.set(max(0, min(minutes, 600)), forKey: key("extra", Calendar.current.startOfDay(for: day)))
        revision += 1
    }

    /// Minutes of finished workouts per start-of-day (capped at 3 h a day – a forgotten timer
    /// must not turn into 3 000 extra kcal).
    static func trainingMinutesByDay(_ workouts: [WorkoutSession], activities: [SportActivity] = [],
                                     calendar: Calendar = .current) -> [Date: Double] {
        var result: [Date: Double] = [:]
        for workout in workouts {
            let minutes = Double(workout.durationSeconds ?? Int(workout.elapsed())) / 60
            result[calendar.startOfDay(for: workout.startedAt), default: 0] += max(0, minutes)
        }
        // Runs, rides and Hyrox sessions logged in the app count as training too.
        for activity in activities where activity.deletedAt == nil {
            result[calendar.startOfDay(for: activity.startedAt), default: 0] += Double(activity.durationSeconds) / 60
        }
        return result.mapValues { min($0, 180) }
    }

    // MARK: Goal

    /// - Parameter trainingMinutes: minutes trained that day (see `trainingMinutesByDay`).
    func goal(on day: Date = .now, profile: UserProfile, bodyWeight: Double?, trainingMinutes: Double) -> Goal {
        let _ = revision
        let targets = EnergyTargetEngine.targets(EnergyInputs(
            weightKg: bodyWeight, targetWeightKg: profile.targetWeightKg, heightCm: profile.heightCm,
            age: profile.age(), sex: profile.sex, phase: profile.goalPhase,
            steps: steps(on: day)?.value, trainingMinutes: trainingMinutes,
            extraActivityMinutes: extraMinutes(on: day)
        ))
        // Own numbers from the profile win; carbs/fat then follow the same split rules.
        if let manual = profile.calorieTarget, manual > 0 {
            let protein = profile.proteinTarget ?? targets.protein
            let fat = Int(max(Double(targets.fat) * 0.9, Double(manual) * 0.25 / 9).rounded())
            let carbs = max(0, (manual - protein * 4 - fat * 9) / 4)
            return Goal(targets: targets, calories: manual, protein: protein, carbs: carbs, fat: fat, isManual: true)
        }
        return Goal(targets: targets, calories: targets.calories, protein: targets.protein,
                    carbs: targets.carbs, fat: targets.fat, isManual: false)
    }

    private func key(_ kind: String, _ day: Date) -> String {
        keyPrefix + kind + "." + String(Int(day.timeIntervalSince1970))
    }
}
