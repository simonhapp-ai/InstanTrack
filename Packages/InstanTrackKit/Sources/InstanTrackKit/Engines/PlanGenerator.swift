import Foundation

/// Everything the onboarding / plan setup collects to build a plan.
public struct PlanRequest: Hashable, Sendable {
    public var name: String
    public var location: TrainingLocation
    public var equipment: Set<AvailableEquipment>
    /// 1 = Monday … 7 = Sunday.
    public var weekdays: [Int]
    public var sessionMinutes: Int
    public var experience: ExperienceLevel
    public var goal: GoalPhase
    public var subGoals: [SubGoal]
    public var injuries: [Injury]
    public var preferredExerciseIds: [UUID]

    public init(
        name: String? = nil, location: TrainingLocation, equipment: Set<AvailableEquipment>, weekdays: [Int],
        sessionMinutes: Int, experience: ExperienceLevel, goal: GoalPhase, subGoals: [SubGoal] = [],
        injuries: [Injury] = [], preferredExerciseIds: [UUID] = []
    ) {
        self.name = name ?? "Mein \(location.displayName)-Plan"
        self.location = location
        self.equipment = equipment
        self.weekdays = Array(Set(weekdays.filter { (1...7).contains($0) })).sorted()
        self.sessionMinutes = sessionMinutes
        self.experience = experience
        self.goal = goal
        self.subGoals = subGoals
        self.injuries = injuries
        self.preferredExerciseIds = preferredExerciseIds
    }
}

/// Deterministic plan generator – no AI. Picks a split from the number of days,
/// fills each day with slots (movement families) and chooses exercises that fit the
/// equipment, limitations, preferences and history.
public enum PlanGenerator {
    /// A slot accepts exercises from these conversion groups / movement patterns.
    struct Slot {
        var label: String
        var groups: [String]
        var patterns: [MovementPattern]
        var muscles: [MuscleGroup]
        var isMain: Bool = false
    }

    enum DayKind {
        case fullBody(Int), push, pull, legs, upper(Int), lower(Int)

        var title: String {
            switch self {
            case .fullBody(let variant): "Ganzkörper \(["A", "B", "C"][variant % 3])"
            case .push: "Push – Drücken"
            case .pull: "Pull – Ziehen"
            case .legs: "Beine"
            case .upper(let variant): "Oberkörper \(["A", "B"][variant % 2])"
            case .lower(let variant): "Unterkörper \(["A", "B"][variant % 2])"
            }
        }

        var focus: WorkoutFocus {
            switch self {
            case .fullBody: .fullBody
            case .push: .push
            case .pull: .pull
            case .legs: .legs
            case .upper: .upper
            case .lower: .lower
            }
        }
    }

    // MARK: Slots per day

    static let horizontalPress = Slot(label: "Brust drücken", groups: ["horizontal_press"], patterns: [.horizontalPush], muscles: [.chest], isMain: true)
    static let inclinePress = Slot(label: "Schrägbank", groups: ["incline_press"], patterns: [.inclinePush], muscles: [.chest])
    static let verticalPress = Slot(label: "Schulter drücken", groups: ["vertical_press"], patterns: [.verticalPush], muscles: [.shoulders], isMain: true)
    static let verticalPull = Slot(label: "Vertikal ziehen", groups: ["vertical_pull"], patterns: [.verticalPull], muscles: [.back], isMain: true)
    static let row = Slot(label: "Rudern", groups: ["horizontal_row"], patterns: [.horizontalPull], muscles: [.back], isMain: true)
    static let squat = Slot(label: "Kniebeuge-Muster", groups: ["squat"], patterns: [.squat], muscles: [.quads], isMain: true)
    static let hinge = Slot(label: "Hüftbeuge", groups: ["hinge"], patterns: [.hinge], muscles: [.hamstrings], isMain: true)
    static let lunge = Slot(label: "Einbeinig", groups: ["lunge"], patterns: [.lunge], muscles: [.quads])
    static let glutes = Slot(label: "Po", groups: ["hip_thrust"], patterns: [.hipExtension], muscles: [.glutes])
    static let legCurl = Slot(label: "Beinbeuger", groups: ["leg_curl"], patterns: [.kneeFlexion], muscles: [.hamstrings])
    static let legExtension = Slot(label: "Beinstrecker", groups: ["leg_extension"], patterns: [.kneeExtension], muscles: [.quads])
    static let calves = Slot(label: "Waden", groups: ["calf_raise"], patterns: [.calfRaise], muscles: [.calves])
    static let chestFly = Slot(label: "Brust isoliert", groups: ["chest_fly"], patterns: [.chestFly], muscles: [.chest])
    static let lateralRaise = Slot(label: "Seitliche Schulter", groups: ["lateral_raise"], patterns: [.shoulderAbduction], muscles: [.shoulders])
    static let rearDelt = Slot(label: "Hintere Schulter", groups: ["rear_delt"], patterns: [.rearDeltFly], muscles: [.shoulders])
    static let biceps = Slot(label: "Bizeps", groups: ["curl"], patterns: [.elbowFlexion], muscles: [.biceps])
    static let triceps = Slot(label: "Trizeps", groups: ["triceps_extension"], patterns: [.elbowExtension], muscles: [.triceps])
    static let core = Slot(label: "Core", groups: ["core_flexion"], patterns: [.coreFlexion, .antiExtension], muscles: [.core])

    static func slots(for kind: DayKind) -> [Slot] {
        switch kind {
        case .fullBody(let variant):
            switch variant % 3 {
            case 0: return [squat, horizontalPress, row, hinge, lateralRaise, core, biceps]
            case 1: return [hinge, verticalPress, verticalPull, lunge, triceps, core, calves]
            default: return [squat, inclinePress, row, glutes, rearDelt, core, biceps]
            }
        case .push: return [horizontalPress, verticalPress, inclinePress, lateralRaise, triceps, chestFly, core]
        case .pull: return [verticalPull, row, rearDelt, biceps, biceps, hinge, core]
        case .legs: return [squat, hinge, lunge, legCurl, calves, glutes, core]
        case .upper(let variant):
            return variant % 2 == 0
                ? [horizontalPress, row, verticalPress, verticalPull, biceps, triceps, lateralRaise]
                : [verticalPull, inclinePress, row, verticalPress, triceps, biceps, rearDelt]
        case .lower(let variant):
            return variant % 2 == 0
                ? [squat, hinge, lunge, legCurl, calves, core, legExtension]
                : [hinge, squat, glutes, legExtension, calves, core, legCurl]
        }
    }

    static func split(days: Int, experience: ExperienceLevel) -> [DayKind] {
        switch days {
        case ...1: return [.fullBody(0)]
        case 2: return [.fullBody(0), .fullBody(1)]
        case 3: return experience == .new || experience == .underOneYear
            ? [.fullBody(0), .fullBody(1), .fullBody(2)]
            : [.push, .pull, .legs]
        case 4: return [.upper(0), .lower(0), .upper(1), .lower(1)]
        case 5: return [.push, .pull, .legs, .upper(0), .lower(0)]
        default: return [.push, .pull, .legs, .push, .pull, .legs]
        }
    }

    static func exerciseCount(minutes: Int) -> Int {
        switch minutes {
        case ..<35: 4
        case ..<50: 5
        case ..<65: 6
        default: 7
        }
    }

    // MARK: Generate

    public static func generate(
        _ request: PlanRequest,
        userId: UUID,
        library: [ExerciseDefinition] = ExerciseLibrary.exercises,
        usage: [UUID: ExerciseUsage] = [:],
        now: Date = .now
    ) -> TrainingPlan {
        let weekdays = request.weekdays.isEmpty ? [1, 3, 5] : Array(request.weekdays.prefix(6))
        let kinds = split(days: weekdays.count, experience: request.experience)
        let available = library.filter { exercise in
            exercise.isAvailable(with: request.equipment) && !request.injuries.contains { $0.excludes(exercise) }
        }
        let count = exerciseCount(minutes: request.sessionMinutes)
        var usedInPlan: [UUID: Int] = [:]

        let days = zip(weekdays, kinds).map { weekday, kind -> PlanDay in
            var slots = slots(for: kind)
            slots = adjust(slots, for: request.subGoals, kind: kind)
            var chosen: [PlannedExercise] = []
            var usedToday = Set<UUID>()
            for slot in slots where chosen.count < count {
                guard let exercise = pick(slot, from: available, request: request, usage: usage,
                                          usedToday: usedToday, usedInPlan: usedInPlan) else { continue }
                usedToday.insert(exercise.id)
                usedInPlan[exercise.id, default: 0] += 1
                let reps = repRange(for: exercise, slot: slot, request: request)
                chosen.append(PlannedExercise(exerciseId: exercise.id, sets: sets(for: slot, request: request),
                                              repMin: reps.lowerBound, repMax: reps.upperBound))
            }
            return PlanDay(weekday: weekday, workout: PlannedWorkout(title: kind.title, focus: kind.focus, exercises: chosen))
        }

        return TrainingPlan(
            userId: userId,
            name: request.name,
            location: request.location,
            equipment: AvailableEquipment.allCases.filter(request.equipment.contains),
            sessionMinutes: request.sessionMinutes,
            subGoals: request.subGoals,
            preferredExerciseIds: request.preferredExerciseIds,
            days: days,
            startsOn: now,
            createdAt: now
        )
    }

    /// Sub-goals reshape the day: extra core, posture work, regional focus.
    static func adjust(_ slots: [Slot], for subGoals: [SubGoal], kind: DayKind) -> [Slot] {
        var result = slots
        func promote(_ slot: Slot, to position: Int) {
            result.removeAll { $0.label == slot.label }
            result.insert(slot, at: min(position, result.count))
        }
        if subGoals.contains(.coreStrength) { promote(core, to: 3) }
        if subGoals.contains(.posture) {
            switch kind {
            case .push, .legs, .lower: break
            default: promote(rearDelt, to: 3); promote(row, to: 1)
            }
        }
        if subGoals.contains(.legsGlutes) {
            switch kind {
            case .legs, .lower, .fullBody: promote(glutes, to: 2)
            default: break
            }
        }
        if subGoals.contains(.upperBody) {
            switch kind {
            case .fullBody: promote(inclinePress, to: 3)
            default: break
            }
        }
        return result
    }

    static func pick(
        _ slot: Slot,
        from library: [ExerciseDefinition],
        request: PlanRequest,
        usage: [UUID: ExerciseUsage],
        usedToday: Set<UUID>,
        usedInPlan: [UUID: Int]
    ) -> ExerciseDefinition? {
        let matching = library.filter { exercise in
            !usedToday.contains(exercise.id)
                && ((exercise.conversionGroup.map(slot.groups.contains) ?? false)
                    || slot.patterns.contains(exercise.movementPattern)
                    && (slot.muscles.isEmpty || slot.muscles.contains(exercise.muscleGroup)))
        }
        let preferred = Set(request.preferredExerciseIds)
        return matching.enumerated().max { lhs, rhs in
            score(lhs.element, slot: slot, preferred: preferred, usage: usage, usedInPlan: usedInPlan, request: request, index: lhs.offset)
                < score(rhs.element, slot: slot, preferred: preferred, usage: usage, usedInPlan: usedInPlan, request: request, index: rhs.offset)
        }?.element
    }

    static func score(
        _ exercise: ExerciseDefinition, slot: Slot, preferred: Set<UUID>, usage: [UUID: ExerciseUsage],
        usedInPlan: [UUID: Int], request: PlanRequest, index: Int
    ) -> Double {
        var score = 0.0
        if preferred.contains(exercise.id) { score += 100 }
        if let used = usage[exercise.id] { score += Double(min(used.sessionCount, 10)) * 4 }
        if slot.isMain && exercise.isCompound { score += 12 }
        if exercise.conversionGroup.map(slot.groups.contains) ?? false { score += 6 }
        // Beginners: machines and dumbbells before heavy barbell lifts.
        if request.experience == .new && exercise.equipment == .barbell { score -= 6 }
        // Posture: unilateral and supported rows.
        if request.subGoals.contains(.posture) && (exercise.loadType == .perHand || exercise.name == "Chest Supported Row") { score += 5 }
        // Variety: the same exercise on several days is fine, but less likely.
        score -= Double(usedInPlan[exercise.id] ?? 0) * 9
        score -= Double(index) * 0.01
        return score
    }

    static func repRange(for exercise: ExerciseDefinition, slot: Slot, request: PlanRequest) -> ClosedRange<Int> {
        if exercise.unitType == .duration { return exercise.repRange }
        if exercise.unitType == .bodyweightReps && exercise.loadType == .bodyweight { return max(5, exercise.targetReps - 4)...exercise.targetReps }
        if request.subGoals.contains(.strength) && slot.isMain && exercise.isCompound { return 4...6 }
        if request.subGoals.contains(.endurance) { return 12...15 }
        if slot.isMain && exercise.isCompound { return request.goal == .cut ? 6...8 : 6...10 }
        return exercise.repRange
    }

    static func sets(for slot: Slot, request: PlanRequest) -> Int {
        switch request.experience {
        case .new: return slot.isMain ? 3 : 2
        case .underOneYear, .oneToThreeYears: return 3
        case .moreThanThreeYears: return slot.isMain ? 4 : 3
        }
    }

    /// Suggested training days for a number of sessions (spread with rest days).
    public static func suggestedWeekdays(count: Int) -> [Int] {
        switch count {
        case ...1: [3]
        case 2: [1, 4]
        case 3: [1, 3, 5]
        case 4: [1, 2, 4, 5]
        case 5: [1, 2, 3, 5, 6]
        default: [1, 2, 3, 4, 5, 6]
        }
    }
}
