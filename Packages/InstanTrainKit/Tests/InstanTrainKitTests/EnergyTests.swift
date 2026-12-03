import XCTest
@testable import InstanTrainKit

final class EnergyTargetTests: XCTestCase {
    func testRestingEnergyMifflinStJeor() {
        XCTAssertEqual(EnergyTargetEngine.restingKcal(weightKg: 80, heightCm: 180, age: 30, sex: .male), 1780, accuracy: 0.1)
        XCTAssertEqual(EnergyTargetEngine.restingKcal(weightKg: 60, heightCm: 165, age: 30, sex: .female), 1320.25, accuracy: 0.1)
    }

    func testTargetWeightDecidesTheDirection() {
        XCTAssertEqual(EnergyTargetEngine.direction(weightKg: 85, targetWeightKg: 78, phase: .bulk), .lose, "target beats phase")
        XCTAssertEqual(EnergyTargetEngine.direction(weightKg: 70, targetWeightKg: 75, phase: .cut), .gain)
        XCTAssertEqual(EnergyTargetEngine.direction(weightKg: 75, targetWeightKg: 75.5, phase: .cut), .maintain)
        XCTAssertEqual(EnergyTargetEngine.direction(weightKg: 75, targetWeightKg: nil, phase: .cut), .lose)
    }

    func testStepsAndTrainingRaiseTodaysTarget() {
        let rest = EnergyTargetEngine.targets(EnergyInputs(weightKg: 80, targetWeightKg: 80, heightCm: 180, age: 30, sex: .male, steps: 3_000))
        // 1 780 × 1.2 = 2 136 → maintain
        XCTAssertEqual(rest.calories, 2140)
        XCTAssertEqual(rest.stepsKcal, 0)
        let active = EnergyTargetEngine.targets(EnergyInputs(weightKg: 80, targetWeightKg: 80, heightCm: 180, age: 30, sex: .male,
                                                             steps: 13_000, trainingMinutes: 60))
        XCTAssertEqual(active.stepsKcal, 400, accuracy: 0.1, "10 000 extra steps ≈ 400 kcal at 80 kg")
        XCTAssertEqual(active.trainingKcal, 304, accuracy: 0.1, "1 h strength ≈ 300 kcal")
        XCTAssertEqual(active.calories, 2840)
        XCTAssertFalse(active.usesDefaults)
    }

    func testLosingAndGainingUseAModeratePace() throws {
        let lose = EnergyTargetEngine.targets(EnergyInputs(weightKg: 90, targetWeightKg: 80, heightCm: 180, age: 35, sex: .male,
                                                           steps: 8_000))
        XCTAssertEqual(lose.direction, .lose)
        XCTAssertEqual(lose.goalKcal, -495, accuracy: 6, "0.5 % of body weight per week")
        // A lazy day: the deficit shrinks so the target never drops below resting energy.
        let lazy = EnergyTargetEngine.targets(EnergyInputs(weightKg: 90, targetWeightKg: 80, heightCm: 180, age: 35, sex: .male))
        XCTAssertEqual(Double(lazy.calories), lazy.restingKcal, accuracy: 5)
        XCTAssertEqual(lose.protein, 198, "2.2 g/kg while losing")
        XCTAssertEqual(try XCTUnwrap(lose.weeksToTarget), 23)
        let gain = EnergyTargetEngine.targets(EnergyInputs(weightKg: 70, targetWeightKg: 76, heightCm: 178, age: 25, sex: .male))
        XCTAssertEqual(gain.direction, .gain)
        XCTAssertEqual(gain.goalKcal, 192.5, accuracy: 6)
        XCTAssertEqual(gain.protein, 126)
        // Macros add up to the calories (±rounding).
        XCTAssertEqual(Double(gain.protein * 4 + gain.carbs * 4 + gain.fat * 9), Double(gain.calories), accuracy: 12)
    }

    func testMissingDataUsesMarkedDefaultsAndNeverGoesBelowRestingEnergy() {
        let unknown = EnergyTargetEngine.targets(EnergyInputs(phase: .cut))
        XCTAssertTrue(unknown.usesDefaults)
        XCTAssertGreaterThanOrEqual(Double(unknown.calories), unknown.restingKcal - 5)
        XCTAssertNil(unknown.weeksToTarget)
    }
}

final class MacroTagAndCalendarTests: XCTestCase {
    func testMacroTags() {
        XCTAssertEqual(MacroTag.tags(for: NutritionValues(calories: 63, protein: 11, carbs: 4, fat: 0.2)), [.protein], "Skyr")
        XCTAssertEqual(MacroTag.tags(for: NutritionValues(calories: 89, protein: 1.1, carbs: 23, fat: 0.3)), [.carbs], "Banane")
        XCTAssertEqual(MacroTag.tags(for: NutritionValues(calories: 579, protein: 21, carbs: 22, fat: 50)), [.fat], "Mandeln")
        XCTAssertEqual(MacroTag.tags(for: NutritionValues(calories: 155, protein: 13, carbs: 1, fat: 11)), [.protein, .fat], "Ei")
        XCTAssertEqual(MacroTag.tags(for: NutritionValues(calories: 100, protein: nil, carbs: 20, fat: 1)), [], "unknown stays unknown")
        XCTAssertEqual(MacroTag.protein.label, "proteinreich")
    }

    func testCalendarMarks() {
        let calendar = Fixtures.calendar
        let today = Fixtures.date(18, hour: 12)
        let day = { (d: Int) in calendar.startOfDay(for: Fixtures.date(d)) }
        let days = ActivityCalendar.build(
            month: today,
            food: [day(16): (2_400, 3), day(17): (1_500, 2), day(18): (800, 1)],
            target: { _ in 2_400 },
            trainedDays: [day(16)],
            plannedWeekdays: [1, 3, 5],  // Mo, Mi, Fr
            today: today, calendar: calendar
        )
        XCTAssertEqual(days.count, 30, "November")
        let byDay = Dictionary(uniqueKeysWithValues: days.map { (calendar.component(.day, from: $0.date), $0) })
        XCTAssertEqual(byDay[16]?.food, .done, "on target")
        XCTAssertEqual(byDay[17]?.food, .partial, "tracked, off target")
        XCTAssertEqual(byDay[18]?.food, .partial, "today: tracked so far")
        XCTAssertEqual(byDay[15]?.food, .missed)
        XCTAssertEqual(byDay[20]?.food, DayMark.none, "future")
        XCTAssertEqual(byDay[16]?.training, .done)
        XCTAssertEqual(byDay[18]?.training, .open, "Wed 18 Nov planned, not done yet")
        XCTAssertEqual(byDay[13]?.training, .missed, "Fri 13 Nov planned, missed")
        XCTAssertEqual(byDay[17]?.training, DayMark.none, "rest day")
        XCTAssertTrue(byDay[18]?.isToday == true)
        XCTAssertEqual(ActivityCalendar.foodMark(calories: 0, entries: 0, target: 2000, isToday: true, isFuture: false), .open)
    }
}
