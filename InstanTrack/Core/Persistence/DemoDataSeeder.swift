import Foundation
import InstanTrackKit

/// Seeds believable history for Demo mode and previews (no Supabase needed).
/// The most recent sessions match the product spec:
/// Bench 80×10/80×9/75×10, Lat Pulldown 65×10/65×9/60×11, Leg Press 180×10/180×9/170×11.
@MainActor
enum DemoDataSeeder {
    static let seededKey = "demo.seeded.v1"

    static func seedIfNeeded(store: LocalStore, defaults: UserDefaults = .standard, now: Date = .now) {
        let key = "\(seededKey).\(store.userId)"
        guard !defaults.bool(forKey: key) else { return }
        seed(store: store, now: now)
        defaults.set(true, forKey: key)
    }

    static func seed(store: LocalStore, now: Date = .now) {
        let calendar = Calendar.current
        func day(_ offset: Int, hour: Int = 18) -> Date {
            let base = calendar.date(byAdding: .day, value: -offset, to: calendar.startOfDay(for: now)) ?? now
            return calendar.date(byAdding: .hour, value: hour, to: base) ?? base
        }
        let uid = store.userId
        func exercise(_ name: String) -> ExerciseDefinition { ExerciseLibrary.exercise(named: name)! }

        func workout(_ focus: WorkoutFocus, daysAgo: Int, minutes: Int, _ items: [(String, [(Double, Int)])]) {
            let start = day(daysAgo)
            let end = start.addingTimeInterval(TimeInterval(minutes * 60))
            let session = WorkoutSession(userId: uid, startedAt: start, endedAt: end, durationSeconds: minutes * 60,
                                         focus: focus, updatedAt: end)
            store.save(session, now: end)
            for (position, item) in items.enumerated() {
                let entry = WorkoutExerciseEntry(userId: uid, workoutId: session.id, exercise: exercise(item.0),
                                                 position: position, plannedSets: item.1.count,
                                                 createdAt: start.addingTimeInterval(TimeInterval(position * 600)))
                store.save(entry, now: end)
                for (index, set) in item.1.enumerated() {
                    let time = entry.createdAt.addingTimeInterval(TimeInterval(index * 150))
                    store.save(SetLog(userId: uid, workoutExerciseId: entry.id, setNumber: index + 1,
                                      weight: set.0, reps: set.1, performedAt: time), now: end)
                }
            }
        }

        // Three weeks of push / pull / legs with gentle progression.
        workout(.push, daysAgo: 20, minutes: 46, [
            ("Bench Press", [(77.5, 10), (75, 10), (75, 9)]),
            ("Lateral Raise", [(8, 12), (8, 12), (8, 11)]),
            ("Triceps Pushdown", [(25, 12), (25, 11), (22.5, 12)]),
        ])
        workout(.pull, daysAgo: 19, minutes: 44, [
            ("Lat Pulldown", [(62.5, 10), (62.5, 10), (60, 10)]),
            ("Seated Cable Row", [(55, 10), (55, 10), (50, 11)]),
            ("Dumbbell Curl", [(12, 10), (12, 9), (10, 12)]),
        ])
        workout(.legs, daysAgo: 18, minutes: 50, [
            ("Leg Press", [(170, 10), (170, 10), (165, 10)]),
            ("Leg Curl", [(40, 12), (40, 11), (37.5, 12)]),
            ("Calf Raise", [(60, 12), (60, 12), (60, 11)]),
        ])
        workout(.push, daysAgo: 13, minutes: 48, [
            ("Bench Press", [(80, 9), (77.5, 10), (75, 10)]),
            ("Lateral Raise", [(8, 12), (8, 12), (8, 12)]),
            ("Triceps Pushdown", [(25, 12), (25, 12), (25, 11)]),
        ])
        workout(.pull, daysAgo: 12, minutes: 45, [
            ("Lat Pulldown", [(65, 9), (62.5, 10), (60, 11)]),
            ("Seated Cable Row", [(57.5, 10), (55, 10), (55, 10)]),
            ("Dumbbell Curl", [(12, 10), (12, 10), (12, 9)]),
        ])
        workout(.legs, daysAgo: 11, minutes: 52, [
            ("Leg Press", [(175, 10), (175, 10), (170, 10)]),
            ("Leg Curl", [(42.5, 11), (40, 12), (40, 11)]),
            ("Calf Raise", [(65, 12), (65, 11), (60, 12)]),
        ])
        workout(.push, daysAgo: 6, minutes: 45, [
            ("Bench Press", [(80, 10), (80, 9), (75, 10)]),
            ("Lateral Raise", [(9, 12), (9, 11), (8, 12)]),
            ("Triceps Pushdown", [(27.5, 12), (25, 12), (25, 12)]),
        ])
        workout(.pull, daysAgo: 5, minutes: 43, [
            ("Lat Pulldown", [(65, 10), (65, 9), (60, 11)]),
            ("Seated Cable Row", [(57.5, 10), (57.5, 10), (55, 10)]),
            ("Dumbbell Curl", [(12, 11), (12, 10), (12, 10)]),
        ])
        workout(.legs, daysAgo: 4, minutes: 51, [
            ("Leg Press", [(180, 10), (180, 9), (170, 11)]),
            ("Leg Curl", [(42.5, 12), (42.5, 11), (40, 12)]),
            ("Calf Raise", [(65, 12), (65, 12), (65, 11)]),
        ])

        // Body weight: older values for the trend, last five match the spec.
        let weights = [80.0, 80.1, 80.0, 80.3, 80.2, 80.2, 80.4, 80.3, 80.4, 80.6, 80.5, 80.8, 80.6]
        for (index, value) in weights.enumerated() {
            let date = day(weights.count - 1 - index, hour: 7)
            store.save(BodyWeightEntry(userId: uid, weightKg: value, measuredAt: date), now: date)
        }

        // Today's nutrition: 2,350 kcal · 165 g protein · 230 g carbs · 70 g fat.
        let meals: [(String, NutritionValues, Int)] = [
            ("Haferflocken mit Whey & Beeren", NutritionValues(calories: 650, protein: 45, carbs: 80, fat: 14), 8),
            ("Hähnchen, Reis & Gemüse", NutritionValues(calories: 850, protein: 62, carbs: 95, fat: 18), 12),
            ("Skyr mit Banane", NutritionValues(calories: 255, protein: 27, carbs: 35, fat: 1), 16),
            ("Lachs mit Kartoffeln", NutritionValues(calories: 595, protein: 31, carbs: 20, fat: 37), 19),
        ]
        for meal in meals {
            let time = day(0, hour: meal.2)
            store.save(FoodEntry(userId: uid, name: meal.0, amount: 1, unit: "Portion", values: meal.1, consumedAt: time), now: time)
        }

        // A product for the "Recent foods" list.
        let skyr = store.save(FoodProduct(userId: uid, barcode: nil, name: "Skyr natur", brand: nil,
                                          per100g: NutritionValues(calories: 63, protein: 11, carbs: 4, fat: 0.2),
                                          servingSize: "150 g", source: .manual))
        store.save(FoodEntry(userId: uid, foodProductId: skyr.id, name: "Skyr natur", amount: 150, unit: "g",
                             values: NutritionCalculator.values(per100g: skyr.per100g, amount: 150),
                             consumedAt: day(1, hour: 16)), now: day(1, hour: 16))

        var profile = UserProfile(id: uid, displayName: "Alex", units: .kg, goalPhase: .bulk,
                                  goalPhaseStartedAt: day(30), calorieTarget: 2600, proteinTarget: 170)
        profile.sex = .male
        profile.birthYear = 1994
        profile.heightCm = 182
        profile.experience = .oneToThreeYears
        profile.goalEndDate = Calendar.current.date(byAdding: .weekOfYear, value: 8, to: now)
        profile.endurance = EnduranceBenchmarks(fiveKSeconds: 26 * 60, maxPushUps: 32, maxPullUps: 7, plankSeconds: 90)
        profile.onboardingCompletedAt = day(30)
        store.save(profile)

        // A gym plan Mo / Mi / Fr so Plan and Home have something to show.
        let plan = PlanGenerator.generate(PlanRequest(
            name: "Gym-Plan", location: .gym, equipment: TrainingLocation.gym.defaultEquipment, weekdays: [1, 3, 5],
            sessionMinutes: 60, experience: .oneToThreeYears, goal: .bulk, subGoals: [.muscle, .coreStrength]
        ), userId: uid, now: day(30))
        store.save(plan)
    }
}
