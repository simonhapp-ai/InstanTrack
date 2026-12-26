import Foundation

public enum BiologicalSex: String, Codable, CaseIterable, Sendable {
    case female, male
    public var title: String { self == .female ? "Weiblich" : "Männlich" }
}

/// Old question ("wie aktiv bist du?", sport included). Only read from files saved before the flexible goal;
/// `EverydayActivity` replaced it.
public enum ActivityLevel: String, Codable, CaseIterable, Sendable {
    case low, light, moderate, high

    public var factor: Double {
        switch self {
        case .low: 1.2
        case .light: 1.375
        case .moderate: 1.55
        case .high: 1.725
        }
    }
}

/// How much someone moves at work and in everyday life – **without** steps and sport. Those are added
/// per day (`EnergyBudget`), so they must not be part of this answer.
public enum EverydayActivity: String, Codable, CaseIterable, Sendable {
    case sitting, standing, physical, heavy

    /// Physical activity level on top of the resting energy, steps and sport excluded.
    public var factor: Double {
        switch self {
        case .sitting: 1.2
        case .standing: 1.3
        case .physical: 1.4
        case .heavy: 1.55
        }
    }

    public var title: String {
        switch self {
        case .sitting: "Meist im Sitzen"
        case .standing: "Viel im Stehen"
        case .physical: "Körperlich"
        case .heavy: "Schwer körperlich"
        }
    }

    public var detail: String {
        switch self {
        case .sitting: "Büro, Schule, Studium, Homeoffice"
        case .standing: "Verkauf, Unterricht, Friseur, viel Haushalt"
        case .physical: "Pflege, Gastro, Handwerk, Lager"
        case .heavy: "Bau, Umzüge, Landwirtschaft"
        }
    }
}

public enum WeightGoal: String, Codable, CaseIterable, Sendable {
    case lose, maintain, gain

    public var title: String {
        switch self {
        case .lose: "Abnehmen"
        case .maintain: "Halten"
        case .gain: "Zunehmen"
        }
    }

    /// Daily energy change vs. maintenance (≈ 0.5 kg/week down, lean gain up).
    public var kcalOffset: Double {
        switch self {
        case .lose: -500
        case .maintain: 0
        case .gain: 300
        }
    }
}

public struct BodyProfile: Codable, Hashable, Sendable {
    public var sex: BiologicalSex
    public var age: Int
    public var heightCm: Double
    public var weightKg: Double
    public var activity: ActivityLevel
    /// nil = saved before the flexible goal and not answered yet: the old fixed goal stays until then.
    public var everyday: EverydayActivity?
    public var goal: WeightGoal

    public init(sex: BiologicalSex = .female, age: Int = 28, heightCm: Double = 170, weightKg: Double = 68,
                activity: ActivityLevel = .light, everyday: EverydayActivity? = .sitting, goal: WeightGoal = .maintain) {
        self.sex = sex
        self.age = age
        self.heightCm = heightCm
        self.weightKg = weightKg
        self.activity = activity
        self.everyday = everyday
        self.goal = goal
    }
}

public struct DailyGoals: Codable, Hashable, Sendable {
    public var kcal: Double
    public var protein: Double
    public var carbs: Double
    public var fat: Double
    public var waterMl: Double

    public init(kcal: Double, protein: Double, carbs: Double, fat: Double, waterMl: Double) {
        self.kcal = kcal
        self.protein = protein
        self.carbs = carbs
        self.fat = fat
        self.waterMl = waterMl
    }

    /// The goal of a day with movement: more energy, the protein goal stays (it follows body weight).
    /// Most of the extra goes to carbs, 30 % to fat – the same fat share as in the base goal.
    public func adding(kcal extra: Double) -> DailyGoals {
        guard extra > 0 else { return self }
        var goals = self
        goals.kcal += extra
        goals.fat += (extra * 0.30 / 9).rounded()
        goals.carbs += (extra * 0.70 / 4).rounded()
        return goals
    }

    public static let standard = DailyGoals(kcal: 2000, protein: 110, carbs: 230, fat: 67, waterMl: 2500)
}

/// The fixed part of the goal, from the body profile: Mifflin-St Jeor × everyday factor, ± goal offset; protein per kg,
/// fat 30 % of energy, carbs the rest. Deterministic, editable afterwards.
public enum GoalCalculator {
    public static func restingEnergy(_ p: BodyProfile) -> Double {
        let base = 10 * p.weightKg + 6.25 * p.heightCm - 5 * Double(p.age)
        return base + (p.sex == .male ? 5 : -161)
    }

    public static func goals(for p: BodyProfile) -> DailyGoals {
        let maintenance = restingEnergy(p) * (p.everyday?.factor ?? p.activity.factor)
        let floor: Double = p.sex == .male ? 1500 : 1200
        let kcal = max(floor, ((maintenance + p.goal.kcalOffset) / 10).rounded() * 10)
        let proteinPerKg: Double = p.goal == .lose ? 2.0 : 1.8
        let protein = (p.weightKg * proteinPerKg).rounded()
        let fat = (kcal * 0.30 / 9).rounded()
        let carbs = max(0, ((kcal - protein * 4 - fat * 9) / 4).rounded())
        let water = max(1500, (p.weightKg * 35 / 250).rounded() * 250)
        return DailyGoals(kcal: kcal, protein: protein, carbs: carbs, fat: fat, waterMl: water)
    }
}

/// When a day counts as "goal reached" – shown in the diary, never needed for a flame.
public struct GoalRule: Codable, Hashable, Sendable {
    /// Calories must land between these fractions of the goal.
    public var minKcalFraction: Double
    public var maxKcalFraction: Double
    /// Protein must reach this fraction of the goal (0 = ignore).
    public var minProteinFraction: Double

    public init(minKcalFraction: Double = 0.85, maxKcalFraction: Double = 1.10, minProteinFraction: Double = 0.8) {
        self.minKcalFraction = minKcalFraction
        self.maxKcalFraction = maxKcalFraction
        self.minProteinFraction = minProteinFraction
    }

    public static let standard = GoalRule()

    public func isMet(_ eaten: Nutrients, goals: DailyGoals) -> Bool {
        guard let kcal = eaten.kcal, kcal > 0 else { return false }
        let ratio = kcal / goals.kcal
        guard ratio >= minKcalFraction, ratio <= maxKcalFraction else { return false }
        if minProteinFraction > 0 {
            return (eaten.protein ?? 0) >= goals.protein * minProteinFraction
        }
        return true
    }
}
