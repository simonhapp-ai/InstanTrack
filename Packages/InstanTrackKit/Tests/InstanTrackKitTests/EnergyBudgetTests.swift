import XCTest
@testable import InstanTrackKit

final class EnergyBudgetTests: XCTestCase {
    private let profile = BodyProfile(sex: .male, age: 30, heightCm: 180, weightKg: 80, everyday: .sitting)
    private let base = DailyGoals(kcal: 2000, protein: 120, carbs: 220, fat: 67, waterMl: 2500)

    private func run(_ minutes: Int, source: ActivitySource = .manual, kcal: Double? = nil) -> Activity {
        Activity(date: .now, kind: .running, minutes: minutes,
                 kcal: kcal ?? Activity.estimatedKcal(kind: .running, minutes: minutes, weightKg: 80),
                 kcalIsEstimate: kcal == nil, source: source)
    }

    func testNoMovementKeepsTheBaseGoal() {
        XCTAssertEqual(EnergyBudget(base: base, profile: profile, manual: [], movement: nil).goals, base)
    }

    func testWithoutAppleHealthANormalDayOnFootIsAssumed() {
        let budget = EnergyBudget(base: base, profile: profile, manual: [], movement: nil, estimatesSteps: true)
        XCTAssertTrue(budget.stepsAreEstimate)
        XCTAssertEqual(budget.stepKcal, 149)
        // A walk logged by hand is part of that day, not on top of it.
        let walk = Activity(date: .now, kind: .walking, minutes: 50, kcal: 200, kcalIsEstimate: true, source: .manual)
        XCTAssertEqual(EnergyBudget(base: base, profile: profile, manual: [walk], movement: nil, estimatesSteps: true).stepKcal, 0)
        // Real steps always win.
        let real = EnergyBudget(base: base, profile: profile, manual: [], movement: DayMovement(steps: 10_000), estimatesSteps: true)
        XCTAssertFalse(real.stepsAreEstimate)
        XCTAssertEqual(real.stepKcal, 299)
    }

    func testStepsRaiseTheGoal() {
        // 10 000 × 180 cm × 0.415 = 7.47 km × 80 kg × 0.5 = 299 kcal
        let budget = EnergyBudget(base: base, profile: profile, manual: [], movement: DayMovement(steps: 10_000))
        XCTAssertEqual(budget.stepKcal, 299)
        XCTAssertEqual(budget.goals.kcal, 2299)
        XCTAssertEqual(budget.goals.protein, 120)
        XCTAssertGreaterThan(budget.goals.carbs, base.carbs)
    }

    func testEstimatedSportCountsWithoutRestingEnergy() {
        // 9 MET × 80 kg × 1 h = 720 gross, 640 on top of resting.
        XCTAssertEqual(run(60).extraKcal, 640)
        XCTAssertEqual(run(60, source: .appleHealth, kcal: 600).extraKcal, 600)
    }

    func testStepsOfARunAreNotCountedTwice() {
        let manual = EnergyBudget(base: base, profile: profile, manual: [run(30)], movement: DayMovement(steps: 4_800))
        XCTAssertEqual(manual.stepKcal, 0)
        XCTAssertEqual(manual.sportKcal, 320)
        let health = DayMovement(steps: 9_800, workoutSteps: 4_800, workouts: [run(30, source: .appleHealth, kcal: 350)])
        let measured = EnergyBudget(base: base, profile: profile, manual: [], movement: health)
        XCTAssertEqual(measured.stepKcal, EnergyBudget.kcal(steps: 5_000, profile: profile))
        XCTAssertEqual(measured.sportKcal, 350)
        XCTAssertEqual(measured.sportSteps, 4_800)
    }

    func testSameWorkoutByHandAndFromHealthCountsOnce() {
        let health = DayMovement(steps: 9_800, workoutSteps: 4_800, workouts: [run(30, source: .appleHealth, kcal: 350)])
        let budget = EnergyBudget(base: base, profile: profile, manual: [run(30)], movement: health)
        XCTAssertEqual(budget.sportKcal, 320)
        XCTAssertEqual(budget.stepKcal, EnergyBudget.kcal(steps: 5_000, profile: profile))
    }

    func testOldProfilesStillDecodeAndKeepTheirGoal() throws {
        let old = #"{"sex":"male","age":30,"heightCm":180,"weightKg":80,"activity":"moderate","goal":"maintain"}"#
        let decoded = try JSONDecoder().decode(BodyProfile.self, from: Data(old.utf8))
        XCTAssertNil(decoded.everyday)
        XCTAssertEqual(GoalCalculator.goals(for: decoded).kcal, 2760)
    }
}
