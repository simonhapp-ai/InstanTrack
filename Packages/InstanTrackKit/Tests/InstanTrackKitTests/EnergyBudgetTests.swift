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

final class PhotoLabelMapperTests: XCTestCase {
    private func label(_ id: String, _ confidence: Double, sure: Bool = true) -> PhotoLabel {
        PhotoLabel(id, confidence: confidence, isReliable: sure)
    }

    func testEveryLabelPointsToALibraryFood() {
        let ids = Set(FoodLibrary.foods.map(\.id))
        XCTAssertEqual(ids.count, FoodLibrary.foods.count, "duplicate id")
        for (label, id) in PhotoLabelMapper.foodIDs.merging(PhotoLabelMapper.vagueIDs, uniquingKeysWith: { a, _ in a }) {
            XCTAssertTrue(ids.contains("lib:\(id)"), "\(label) → \(id)")
        }
    }

    func testADishSwallowsItsIngredients() {
        let guess = PhotoLabelMapper.guess([label("tomato", 0.9), label("pizza", 0.8), label("cheese", 0.7), label("food", 0.99)])
        XCTAssertEqual(guess.found.map(\.name), ["Pizza Margherita"])
        XCTAssertEqual(guess.suggestions.map(\.name), ["Tomate", "Gouda"])
    }

    func testSeveralIngredientsAndNoDuplicates() {
        let guess = PhotoLabelMapper.guess([label("banana", 0.9), label("blueberry", 0.8), label("dumpling", 0.05, sure: false),
                                            label("yogurt", 0.3, sure: false)])
        XCTAssertEqual(guess.found.map(\.id), ["lib:banane", "lib:heidelbeeren"])
        XCTAssertEqual(guess.suggestions.map(\.id), ["lib:joghurt"])
    }

    func testVagueLabelsAreOnlyOffered() {
        let guess = PhotoLabelMapper.guess([label("bread", 0.95)])
        XCTAssertTrue(guess.found.isEmpty)
        XCTAssertEqual(guess.suggestions.count, 1)
    }

    func testAFriedEggIsNotAlsoAnEgg() {
        let guess = PhotoLabelMapper.guess([label("egg", 0.6, sure: false), label("fried_egg", 0.51)])
        XCTAssertEqual(guess.found.map(\.id), ["lib:spiegelei"])
        XCTAssertTrue(guess.suggestions.isEmpty)
    }

    func testNoFoodNoGuess() {
        XCTAssertTrue(PhotoLabelMapper.guess([label("cat", 0.99), label("furniture", 0.9)]).isEmpty)
    }
}
