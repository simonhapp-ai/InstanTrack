import Foundation

/// What Apple Health knows about one day. Stays on the device.
public struct DayMovement: Codable, Hashable, Sendable {
    /// All steps of the day.
    public var steps: Double
    /// Steps taken during the workouts below – their energy is already in the workout.
    public var workoutSteps: Double
    public var workouts: [Activity]

    public init(steps: Double = 0, workoutSteps: Double = 0, workouts: [Activity] = []) {
        self.steps = steps
        self.workoutSteps = workoutSteps
        self.workouts = workouts
    }
}

/// The flexible part of the daily goal: steps and sport raise it, everything else is the fixed base goal.
/// Deterministic, and nothing counts twice (resting energy, steps during a run, a run logged by hand *and* by the watch).
public struct EnergyBudget: Hashable, Sendable {
    public var base: DailyGoals
    public var stepKcal: Double
    public var sportKcal: Double
    /// Steps that belong to a workout and therefore only count there.
    public var sportSteps: Double = 0
    /// Nobody counted the steps: a normal day on foot is assumed (always shown as an estimate).
    public var stepsAreEstimate = false

    /// Without Apple Health: about what adults walk on an ordinary day.
    public static let typicalSteps: Double = 5_000

    public init(base: DailyGoals, stepKcal: Double = 0, sportKcal: Double = 0) {
        self.base = base
        self.stepKcal = stepKcal
        self.sportKcal = sportKcal
    }

    /// `estimatesSteps`: Apple Health gives us no steps at all (not allowed, or no data for days).
    public init(base: DailyGoals, profile: BodyProfile, manual: [Activity], movement: DayMovement?, estimatesSteps: Bool = false) {
        let known = movement?.steps ?? 0
        let isEstimate = estimatesSteps && known == 0
        let steps = isEstimate ? Self.typicalSteps : known
        let sport = Self.activities(manual: manual, movement: movement)
        // Steps during Health workouts are measured. Workouts logged by hand have no exact time, so theirs are
        // estimated from the duration – unless Health saw the same kind of workout.
        let measured = Set((movement?.workouts ?? []).map(\.kind))
        let manualSteps = manual.filter { !measured.contains($0.kind) }.reduce(0) { $0 + $1.kind.stepsPerMinute * Double($1.minutes) }
        let free = max(0, steps - (movement?.workoutSteps ?? 0) - manualSteps)
        self.init(base: base, stepKcal: Self.kcal(steps: free, profile: profile),
                  sportKcal: sport.reduce(0) { $0 + $1.extraKcal })
        sportSteps = isEstimate ? 0 : steps - free
        stepsAreEstimate = isEstimate
    }

    public var extraKcal: Double { stepKcal + sportKcal }
    public var goals: DailyGoals { base.adding(kcal: extraKcal) }

    /// Net energy of walking: ≈ 0.5 kcal per kg and km (resting is in the base goal), step length ≈ 41.5 % of the height.
    public static func kcal(steps: Double, profile: BodyProfile) -> Double {
        let km = steps * profile.heightCm * 0.415 / 100_000
        return (km * profile.weightKg * 0.5).rounded()
    }

    /// All sport of a day. What was logged by hand wins over a Health workout of the same kind.
    public static func activities(manual: [Activity], movement: DayMovement?) -> [Activity] {
        let logged = Set(manual.map(\.kind))
        return (manual + (movement?.workouts ?? []).filter { !logged.contains($0.kind) }).sorted { $0.date < $1.date }
    }
}
