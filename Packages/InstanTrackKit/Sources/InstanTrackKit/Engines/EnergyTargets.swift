import Foundation

// Calories and macros the app derives itself – most people don't know a calorie target, but
// they know what they want to weigh. Every value is an estimate and shown as one.

/// Where the body weight should go.
public enum WeightDirection: String, Sendable, Hashable {
    case lose, gain, maintain

    public var displayName: String {
        switch self {
        case .lose: "Abnehmen"
        case .gain: "Aufbauen"
        case .maintain: "Gewicht halten"
        }
    }
}

public struct EnergyInputs: Hashable, Sendable {
    public var weightKg: Double?
    public var targetWeightKg: Double?
    public var heightCm: Double?
    public var age: Int?
    public var sex: Sex?
    public var phase: GoalPhase
    /// Today's steps (Apple Health or entered by hand).
    public var steps: Double?
    /// Minutes of strength training logged today.
    public var trainingMinutes: Double
    /// Extra activity entered by hand (e.g. cycling), in minutes of moderate cardio.
    public var extraActivityMinutes: Double

    public init(weightKg: Double? = nil, targetWeightKg: Double? = nil, heightCm: Double? = nil, age: Int? = nil,
                sex: Sex? = nil, phase: GoalPhase = .maintenance, steps: Double? = nil,
                trainingMinutes: Double = 0, extraActivityMinutes: Double = 0) {
        self.weightKg = weightKg
        self.targetWeightKg = targetWeightKg
        self.heightCm = heightCm
        self.age = age
        self.sex = sex
        self.phase = phase
        self.steps = steps
        self.trainingMinutes = trainingMinutes
        self.extraActivityMinutes = extraActivityMinutes
    }
}

public struct EnergyTargets: Hashable, Sendable {
    /// Resting energy (Mifflin-St Jeor).
    public var restingKcal: Double
    /// Daily life at a desk-ish level (resting × 1.2, includes ~3 000 steps).
    public var baselineKcal: Double
    public var stepsKcal: Double
    public var trainingKcal: Double
    /// Deficit (negative) or surplus (positive) for the weight goal.
    public var goalKcal: Double
    public var direction: WeightDirection
    /// Today's target (rounded to 10 kcal).
    public var calories: Int
    public var protein: Int
    public var fat: Int
    public var carbs: Int
    /// Weeks until the target weight at the planned pace (nil without a target).
    public var weeksToTarget: Int?
    /// Missing inputs were filled with defaults (weight, height, age or sex).
    public var usesDefaults: Bool

    /// Calories burned today (everything except the goal adjustment).
    public var burnedKcal: Double { baselineKcal + stepsKcal + trainingKcal }
}

public enum EnergyTargetEngine {
    /// Steps already covered by the 1.2 desk factor.
    public static let baselineSteps = 3_000.0
    /// ≈ 0.04 kcal per step at 80 kg.
    public static let kcalPerStepPerKg = 0.0005
    /// Net METs above the baseline: strength training ≈ 5 METs, moderate cardio ≈ 6.
    public static let strengthNetMET = 3.8
    public static let cardioNetMET = 4.8
    /// Pace: lose ~0.5 % of body weight per week, gain ~0.25 % (lean bulk).
    public static let losePacePerWeek = 0.005
    public static let gainPacePerWeek = 0.0025
    public static let kcalPerKgTissue = 7_700.0

    public static func restingKcal(weightKg: Double, heightCm: Double, age: Int, sex: Sex?) -> Double {
        let base = 10 * weightKg + 6.25 * heightCm - 5 * Double(age)
        switch sex {
        case .male: return base + 5
        case .female: return base - 161
        case .diverse, nil: return base - 78
        }
    }

    public static func direction(weightKg: Double?, targetWeightKg: Double?, phase: GoalPhase) -> WeightDirection {
        if let weight = weightKg, let target = targetWeightKg {
            if target < weight - 1 { return .lose }
            if target > weight + 1 { return .gain }
            return .maintain
        }
        switch phase {
        case .cut: return .lose
        case .bulk: return .gain
        case .maintenance: return .maintain
        }
    }

    public static func targets(_ input: EnergyInputs) -> EnergyTargets {
        let defaultHeight: Double = input.sex == .female ? 165 : (input.sex == .male ? 178 : 172)
        let weight = input.weightKg ?? (input.sex == .female ? 65 : 78)
        let height = input.heightCm ?? defaultHeight
        let age = input.age ?? 30
        let usesDefaults = input.weightKg == nil || input.heightCm == nil || input.age == nil || input.sex == nil

        let resting = restingKcal(weightKg: weight, heightCm: height, age: age, sex: input.sex)
        let baseline = resting * 1.2
        let steps = max(0, (input.steps ?? 0) - baselineSteps) * kcalPerStepPerKg * weight
        let training = strengthNetMET * weight * input.trainingMinutes / 60 + cardioNetMET * weight * input.extraActivityMinutes / 60
        let burned = baseline + steps + training

        let direction = direction(weightKg: input.weightKg, targetWeightKg: input.targetWeightKg, phase: input.phase)
        let goal: Double = switch direction {
        case .lose: -min(weight * losePacePerWeek * kcalPerKgTissue / 7, burned * 0.25)
        case .gain: min(weight * gainPacePerWeek * kcalPerKgTissue / 7, 350)
        case .maintain: 0
        }
        // Never below resting energy.
        let calories = max(resting, burned + goal)
        let roundedCalories = Int((calories / 10).rounded() * 10)

        let proteinPerKg = direction == .lose ? 2.2 : 1.8
        let protein = (weight * proteinPerKg).rounded()
        let fat = max(weight * 0.8, Double(roundedCalories) * 0.25 / 9).rounded()
        let carbs = max(0, (Double(roundedCalories) - protein * 4 - fat * 9) / 4).rounded()

        var weeks: Int?
        if let target = input.targetWeightKg, let current = input.weightKg, direction != .maintain {
            let pace = weight * (direction == .lose ? losePacePerWeek : gainPacePerWeek)
            weeks = Int((abs(target - current) / pace).rounded(.up))
        }
        return EnergyTargets(restingKcal: resting, baselineKcal: baseline, stepsKcal: steps, trainingKcal: training,
                             goalKcal: Double(roundedCalories) - burned, direction: direction, calories: roundedCalories,
                             protein: Int(protein), fat: Int(fat), carbs: Int(carbs), weeksToTarget: weeks,
                             usesDefaults: usesDefaults)
    }
}

// MARK: - Macro tags for foods

public enum MacroTag: String, CaseIterable, Sendable, Hashable {
    case protein, carbs, fat

    public var label: String {
        switch self {
        case .protein: "proteinreich"
        case .carbs: "kohlenhydratreich"
        case .fat: "fettreich"
        }
    }

    /// Tags from the energy share of each macro (per 100 g). Unknown values → no tag.
    public static func tags(for values: NutritionValues) -> [MacroTag] {
        guard let protein = values.protein, let carbs = values.carbs, let fat = values.fat else { return [] }
        let energy = protein * 4 + carbs * 4 + fat * 9
        guard energy > 20 else { return [] }
        var tags: [MacroTag] = []
        if protein * 4 / energy >= 0.3 { tags.append(.protein) }
        if carbs * 4 / energy >= 0.5 { tags.append(.carbs) }
        if fat * 9 / energy >= 0.4 { tags.append(.fat) }
        return tags
    }
}

// MARK: - Activity calendar (food + training per day)

/// How a day looks for one habit.
public enum DayMark: String, Sendable, Hashable {
    /// Nothing to show (future, or nothing planned / tracked).
    case none
    /// Today, not done yet (hollow).
    case open
    /// Planned/expected but not done (faint hollow).
    case missed
    /// Tracked but the goal was missed (food logged, calories off target).
    case partial
    /// Done / goal reached (filled).
    case done
}

public struct CalendarDay: Hashable, Sendable, Identifiable {
    public var date: Date
    public var food: DayMark
    public var training: DayMark
    public var isToday: Bool
    public var isFuture: Bool
    public var id: Date { date }
}

public enum ActivityCalendar {
    /// Calories within ±10 % of the target count as reached.
    public static let tolerance = 0.10

    public static func foodMark(calories: Double, entries: Int, target: Double?, isToday: Bool, isFuture: Bool) -> DayMark {
        if isFuture { return .none }
        if entries == 0 { return isToday ? .open : .missed }
        if isToday { return .partial }
        guard let target, target > 0 else { return .partial }
        return abs(calories - target) <= target * tolerance ? .done : .partial
    }

    public static func trainingMark(trained: Bool, planned: Bool, isToday: Bool, isFuture: Bool) -> DayMark {
        if trained { return .done }
        if isFuture { return .none }
        if isToday { return planned ? .open : .none }
        return planned ? .missed : .none
    }

    /// All days of the month containing `month`.
    public static func days(inMonthOf month: Date, calendar: Calendar = .current) -> [Date] {
        guard let interval = calendar.dateInterval(of: .month, for: month) else { return [] }
        var days: [Date] = []
        var day = interval.start
        while day < interval.end {
            days.append(day)
            guard let next = calendar.date(byAdding: .day, value: 1, to: day) else { break }
            day = next
        }
        return days
    }

    /// - Parameters:
    ///   - food: calories and number of entries per start-of-day.
    ///   - target: calorie target for a day (it depends on that day's steps and training).
    ///   - trainedDays: start-of-days with a finished workout.
    ///   - plannedWeekdays: 1 = Monday … 7 = Sunday.
    ///   - isPlanned: overrides `plannedWeekdays` per day (adapted weeks).
    public static func build(month: Date, food: [Date: (calories: Double, entries: Int)], target: (Date) -> Double?,
                             trainedDays: Set<Date>, plannedWeekdays: Set<Int> = [], isPlanned: ((Date) -> Bool)? = nil,
                             today: Date = .now, calendar: Calendar = .current) -> [CalendarDay] {
        let todayStart = calendar.startOfDay(for: today)
        return days(inMonthOf: month, calendar: calendar).map { day in
            let isToday = day == todayStart
            let isFuture = day > todayStart
            let entry = food[day]
            let weekday = TrainingPlan.weekday(of: day, calendar: calendar)
            return CalendarDay(
                date: day,
                food: foodMark(calories: entry?.calories ?? 0, entries: entry?.entries ?? 0, target: target(day),
                               isToday: isToday, isFuture: isFuture),
                training: trainingMark(trained: trainedDays.contains(day), planned: isPlanned?(day) ?? plannedWeekdays.contains(weekday),
                                       isToday: isToday, isFuture: isFuture),
                isToday: isToday, isFuture: isFuture
            )
        }
    }
}
