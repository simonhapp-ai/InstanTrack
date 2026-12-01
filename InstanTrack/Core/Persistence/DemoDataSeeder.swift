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

    static let foodSeededKey = "demo.seeded.food.v1"

    /// Three weeks of food for the activity calendar and tagged recent foods (also for older demo installs).
    static func seedFoodHistoryIfNeeded(store: LocalStore, defaults: UserDefaults = .standard, now: Date = .now) {
        let key = "\(foodSeededKey).\(store.userId)"
        guard !defaults.bool(forKey: key) else { return }
        seedFoodHistory(store: store, now: now)
        defaults.set(true, forKey: key)
    }

    static func seedFoodHistory(store: LocalStore, now: Date = .now) {
        let calendar = Calendar.current
        let uid = store.userId
        func day(_ offset: Int, hour: Int) -> Date {
            let base = calendar.date(byAdding: .day, value: -offset, to: calendar.startOfDay(for: now)) ?? now
            return calendar.date(byAdding: .hour, value: hour, to: base) ?? base
        }
        // Older demo installs had fixed targets; the app now derives them from the desired weight.
        if var profile = store.value(UserProfile.self, id: uid), profile.calorieTarget == 2600 {
            profile.calorieTarget = nil
            profile.proteinTarget = nil
            if profile.targetWeightKg == nil { profile.targetWeightKg = 83 }
            store.save(profile)
        }
        let profile = store.value(UserProfile.self, id: uid)

        func product(_ name: String, _ kcal: Double, _ protein: Double, _ carbs: Double, _ fat: Double) -> FoodProduct {
            store.save(FoodProduct(userId: uid, barcode: nil, name: name, brand: nil,
                                   per100g: NutritionValues(calories: kcal, protein: protein, carbs: carbs, fat: fat),
                                   source: .manual))
        }
        let oats = product("Haferflocken", 372, 13.5, 58.7, 7)
        let chicken = product("Hähnchenbrust", 110, 23, 0, 1.5)
        let rice = product("Basmatireis gekocht", 130, 2.7, 28, 0.3)
        let almonds = product("Mandeln", 600, 21, 7, 52)
        let banana = product("Banane", 89, 1.1, 20, 0.3)
        let salmon = product("Lachsfilet", 200, 20, 0, 13)
        let eggs = product("Eier", 145, 12.6, 0.7, 10)
        let bread = product("Vollkornbrot", 220, 8, 40, 2)

        let minutes = EnergyService.trainingMinutesByDay(LocalWorkoutRepository(store: store).completedWorkouts(), calendar: calendar)
        let skipped: Set<Int> = [5, 12, 13, 19, 24]
        let offTarget: Set<Int> = [3, 9, 16, 22]
        for offset in 1...26 where !skipped.contains(offset) {
            let start = calendar.startOfDay(for: day(offset, hour: 0))
            let target = EnergyTargetEngine.targets(EnergyInputs(
                weightKg: 80.5, targetWeightKg: profile?.targetWeightKg, heightCm: profile?.heightCm,
                age: profile?.age(now: now), sex: profile?.sex, phase: profile?.goalPhase ?? .bulk,
                steps: 7_000, trainingMinutes: minutes[start] ?? 0
            )).calories
            var meals: [(FoodProduct, Double, Int)] = [(oats, 90, 7), (chicken, 200, 12), (rice, 250, 12)]
            meals.append(offset.isMultiple(of: 2) ? (almonds, 30, 16) : (banana, 120, 16))
            if offset.isMultiple(of: 3) {
                meals.append((salmon, 180, 19))
            } else {
                meals += [(eggs, 150, 19), (bread, 100, 19)]
            }
            var eaten = 0.0
            for (food, amount, hour) in meals {
                let values = NutritionCalculator.values(per100g: food.per100g, amount: amount)
                eaten += values.calories ?? 0
                let time = day(offset, hour: hour)
                store.save(FoodEntry(userId: uid, foodProductId: food.id, name: food.name, amount: amount, unit: "g",
                                     values: values, consumedAt: time), now: time)
            }
            let factor = offTarget.contains(offset) ? 0.75 : [0.97, 1.02, 1.0, 0.95][offset % 4]
            let rest = Double(target) * factor - eaten
            if rest > 50 {
                let time = day(offset, hour: 21)
                let values = NutritionValues(calories: rest.rounded(), protein: (rest * 0.2 / 4).rounded(),
                                             carbs: (rest * 0.5 / 4).rounded(), fat: (rest * 0.3 / 9).rounded())
                store.save(FoodEntry(userId: uid, name: "Abendessen & Snacks", amount: 1, unit: "Portion",
                                     values: values, consumedAt: time), now: time)
            }
        }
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
                                  goalPhaseStartedAt: day(30))
        profile.sex = .male
        profile.birthYear = 1994
        profile.heightCm = 182
        profile.targetWeightKg = 83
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
