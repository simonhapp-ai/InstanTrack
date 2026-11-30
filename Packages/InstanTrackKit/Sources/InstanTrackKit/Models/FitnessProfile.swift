import Foundation

public enum Sex: String, Codable, CaseIterable, Sendable, Hashable {
    case male, female, diverse

    public var displayName: String {
        switch self {
        case .male: "Männlich"
        case .female: "Weiblich"
        case .diverse: "Divers"
        }
    }
}

public enum ExperienceLevel: String, Codable, CaseIterable, Sendable, Hashable {
    case new
    case underOneYear = "under_one_year"
    case oneToThreeYears = "one_to_three_years"
    case moreThanThreeYears = "more_than_three_years"

    public var displayName: String {
        switch self {
        case .new: "Neu dabei"
        case .underOneYear: "Unter 1 Jahr"
        case .oneToThreeYears: "1–3 Jahre"
        case .moreThanThreeYears: "Über 3 Jahre"
        }
    }

    public var detail: String {
        switch self {
        case .new: "Ich fange gerade an oder starte neu."
        case .underOneYear: "Ich kenne die Grundübungen."
        case .oneToThreeYears: "Ich trainiere regelmäßig und steigere mich."
        case .moreThanThreeYears: "Ich trainiere seit Jahren strukturiert."
        }
    }

    /// Prior for the strength index when no lifts are known (1.0 = intermediate standard).
    public var strengthPrior: Double {
        switch self {
        case .new: 0.5
        case .underOneYear: 0.72
        case .oneToThreeYears: 1.0
        case .moreThanThreeYears: 1.25
        }
    }
}

/// A lift the user reports, e.g. bench press 80 kg × 8. Weight in kg as logged (per hand for dumbbells).
public struct StrengthBenchmark: Codable, Hashable, Sendable, Identifiable {
    public var id: UUID { exerciseId }
    public var exerciseId: UUID
    public var weight: Double
    public var reps: Int

    public init(exerciseId: UUID, weight: Double, reps: Int) {
        self.exerciseId = exerciseId
        self.weight = weight
        self.reps = reps
    }

    enum CodingKeys: String, CodingKey {
        case weight, reps
        case exerciseId = "exercise_id"
    }
}

/// Endurance values the user enters (no Apple Health data – that stays on the device).
public struct EnduranceBenchmarks: Codable, Hashable, Sendable {
    public var fiveKSeconds: Int?
    public var maxPushUps: Int?
    public var maxPullUps: Int?
    public var plankSeconds: Int?

    public init(fiveKSeconds: Int? = nil, maxPushUps: Int? = nil, maxPullUps: Int? = nil, plankSeconds: Int? = nil) {
        self.fiveKSeconds = fiveKSeconds
        self.maxPushUps = maxPushUps
        self.maxPullUps = maxPullUps
        self.plankSeconds = plankSeconds
    }

    public var isEmpty: Bool { fiveKSeconds == nil && maxPushUps == nil && maxPullUps == nil && plankSeconds == nil }

    enum CodingKeys: String, CodingKey {
        case fiveKSeconds = "five_k_seconds"
        case maxPushUps = "max_push_ups"
        case maxPullUps = "max_pull_ups"
        case plankSeconds = "plank_seconds"
    }
}

public enum Injury: String, Codable, CaseIterable, Sendable, Hashable, Identifiable {
    case shoulder, knee, lowerBack = "lower_back", elbow, wrist

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .shoulder: "Schulter"
        case .knee: "Knie"
        case .lowerBack: "Unterer Rücken"
        case .elbow: "Ellbogen"
        case .wrist: "Handgelenk"
        }
    }

    /// Exercises left out of generated plans for this limitation.
    public func excludes(_ exercise: ExerciseDefinition) -> Bool {
        let name = exercise.name
        switch self {
        case .shoulder:
            return ["Overhead Press", "Dips", "Pike Push-Up", "Machine Shoulder Press"].contains(name)
        case .knee:
            return exercise.movementPattern == .lunge || ["Leg Extension", "Hack Squat", "Squat"].contains(name)
        case .lowerBack:
            return ["Deadlift", "Barbell Row", "Romanian Deadlift", "Squat", "Dumbbell Romanian Deadlift"].contains(name)
        case .elbow:
            return ["Overhead Triceps Extension", "Barbell Curl", "Dips"].contains(name)
        case .wrist:
            return ["Push-Up", "Pike Push-Up", "Barbell Curl"].contains(name)
        }
    }
}

public enum SubGoal: String, Codable, CaseIterable, Sendable, Hashable, Identifiable {
    case strength, muscle, endurance
    case coreStrength = "core_strength"
    case posture
    case upperBody = "upper_body"
    case legsGlutes = "legs_glutes"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .strength: "Maximalkraft"
        case .muscle: "Muskelaufbau"
        case .endurance: "Kraftausdauer"
        case .coreStrength: "Core-Stärke"
        case .posture: "Haltung & Dysbalancen"
        case .upperBody: "Fokus Oberkörper"
        case .legsGlutes: "Fokus Beine & Po"
        }
    }

    public var symbol: String {
        switch self {
        case .strength: "bolt.fill"
        case .muscle: "figure.strengthtraining.traditional"
        case .endurance: "repeat"
        case .coreStrength: "figure.core.training"
        case .posture: "figure.stand"
        case .upperBody: "figure.arms.open"
        case .legsGlutes: "figure.step.training"
        }
    }
}

/// Equipment that can be available at a training location.
public enum AvailableEquipment: String, Codable, CaseIterable, Sendable, Hashable, Identifiable {
    case barbell, rack, bench, dumbbells
    case pullUpBar = "pull_up_bar"
    case dipBars = "dip_bars"
    case machines, cables

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .barbell: "Langhantel"
        case .rack: "Rack / Ständer"
        case .bench: "Hantelbank"
        case .dumbbells: "Kurzhanteln"
        case .pullUpBar: "Klimmzugstange"
        case .dipBars: "Dip-Barren"
        case .machines: "Maschinen"
        case .cables: "Kabelzug"
        }
    }
}

public enum TrainingLocation: String, Codable, CaseIterable, Sendable, Hashable, Identifiable {
    case gym, home, other

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .gym: "Gym"
        case .home: "Zuhause"
        case .other: "Unterwegs"
        }
    }

    public var symbol: String {
        switch self {
        case .gym: "dumbbell.fill"
        case .home: "house.fill"
        case .other: "suitcase.fill"
        }
    }

    public var defaultEquipment: Set<AvailableEquipment> {
        switch self {
        case .gym: Set(AvailableEquipment.allCases)
        case .home: [.dumbbells]
        case .other: []
        }
    }
}

/// One exercise in a planned workout. Target weights are computed live from history
/// and the strength profile, so a plan never goes stale.
public struct PlannedExercise: Codable, Hashable, Sendable, Identifiable {
    public var id: UUID { exerciseId }
    public var exerciseId: UUID
    public var sets: Int
    public var repMin: Int
    public var repMax: Int

    public init(exerciseId: UUID, sets: Int, repMin: Int, repMax: Int) {
        self.exerciseId = exerciseId
        self.sets = sets
        self.repMin = repMin
        self.repMax = repMax
    }

    enum CodingKeys: String, CodingKey {
        case sets
        case exerciseId = "exercise_id"
        case repMin = "rep_min"
        case repMax = "rep_max"
    }
}

public struct PlannedWorkout: Codable, Hashable, Sendable, Identifiable {
    public var id: UUID
    public var title: String
    public var focus: WorkoutFocus
    public var exercises: [PlannedExercise]

    public init(id: UUID = UUID(), title: String, focus: WorkoutFocus, exercises: [PlannedExercise]) {
        self.id = id
        self.title = title
        self.focus = focus
        self.exercises = exercises
    }

    /// Rough duration: work time per set plus rest (longer for compound lifts).
    public func estimatedMinutes(exercise: (UUID) -> ExerciseDefinition?) -> Int {
        let seconds = exercises.reduce(0.0) { total, planned in
            let compound = exercise(planned.exerciseId)?.isCompound ?? false
            return total + Double(planned.sets) * (45 + (compound ? 120 : 75))
        }
        return max(10, Int((seconds / 60 / 5).rounded()) * 5)
    }
}

/// A workout scheduled on a weekday (1 = Monday … 7 = Sunday).
public struct PlanDay: Codable, Hashable, Sendable, Identifiable {
    public var id: Int { weekday }
    public var weekday: Int
    public var workout: PlannedWorkout

    public init(weekday: Int, workout: PlannedWorkout) {
        self.weekday = weekday
        self.workout = workout
    }

    public static func shortName(_ weekday: Int) -> String {
        ["Mo", "Di", "Mi", "Do", "Fr", "Sa", "So"][max(0, min(6, weekday - 1))]
    }

    public static func longName(_ weekday: Int) -> String {
        ["Montag", "Dienstag", "Mittwoch", "Donnerstag", "Freitag", "Samstag", "Sonntag"][max(0, min(6, weekday - 1))]
    }
}

/// A training plan for one location. Synced to `training_plans`.
public struct TrainingPlan: Codable, Hashable, Sendable, Identifiable {
    public var id: UUID
    public var userId: UUID
    public var name: String
    public var location: TrainingLocation
    public var equipment: [AvailableEquipment]
    public var sessionMinutes: Int
    public var subGoals: [SubGoal]
    public var preferredExerciseIds: [UUID]
    public var days: [PlanDay]
    public var isActive: Bool
    public var startsOn: Date
    public var createdAt: Date
    public var updatedAt: Date
    public var deletedAt: Date?

    public init(
        id: UUID = UUID(), userId: UUID, name: String, location: TrainingLocation, equipment: [AvailableEquipment],
        sessionMinutes: Int, subGoals: [SubGoal], preferredExerciseIds: [UUID], days: [PlanDay], isActive: Bool = true,
        startsOn: Date = .now, createdAt: Date = .now, updatedAt: Date? = nil, deletedAt: Date? = nil
    ) {
        self.id = id
        self.userId = userId
        self.name = name
        self.location = location
        self.equipment = equipment
        self.sessionMinutes = sessionMinutes
        self.subGoals = subGoals
        self.preferredExerciseIds = preferredExerciseIds
        self.days = days.sorted { $0.weekday < $1.weekday }
        self.isActive = isActive
        self.startsOn = startsOn
        self.createdAt = createdAt
        self.updatedAt = updatedAt ?? createdAt
        self.deletedAt = deletedAt
    }

    public var weekdays: [Int] { days.map(\.weekday) }

    public func day(for weekday: Int) -> PlanDay? { days.first { $0.weekday == weekday } }

    /// 1 = Monday … 7 = Sunday.
    public static func weekday(of date: Date, calendar: Calendar = .current) -> Int {
        let sundayBased = calendar.component(.weekday, from: date) // 1 = Sunday
        return (sundayBased + 5) % 7 + 1
    }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case id, name, location, equipment, days
        case userId = "user_id"
        case sessionMinutes = "session_minutes"
        case subGoals = "sub_goals"
        case preferredExerciseIds = "preferred_exercise_ids"
        case isActive = "is_active"
        case startsOn = "starts_on"
        case createdAt = "created_at"
        case updatedAt = "updated_at"
        case deletedAt = "deleted_at"
    }
}
