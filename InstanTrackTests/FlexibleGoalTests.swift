import XCTest
import InstanTrackKit
@testable import InstanTrack

@MainActor
final class FlexibleGoalTests: XCTestCase {
    private let base = DailyGoals(kcal: 2000, protein: 0, carbs: 220, fat: 67, waterMl: 2500)

    private func makeModel(everyday: EverydayActivity? = .sitting) -> AppModel {
        var data = AppData()
        data.profile = BodyProfile(sex: .male, age: 30, heightCm: 180, weightKg: 80, everyday: everyday)
        data.goals = base
        let model = AppModel(store: LocalStore(fileName: "test-\(UUID().uuidString).json"), data: data)
        let date = Calendar.current.date(from: DateComponents(year: 2026, month: 12, day: 8, hour: 18))!
        model.now = { date }
        return model
    }

    private func eat(_ kcal: Double, daysAgo: Int, in model: AppModel) {
        let food = FoodItem(id: "test", name: "Test", emoji: "🍽️", category: .dish, per100: Nutrients(kcal: kcal), portions: [], source: .custom)
        let day = model.today.adding(days: -daysAgo)
        let meal = Meal(date: day.date(), slot: .midday, items: [LoggedFood(food: food, amount: 100, amountIsEstimate: false, origin: .search)])
        model.mutate { $0.meals.append(meal) }
    }

    func testStepsAndSportRaiseTodaysGoalOnly() async {
        let model = makeModel()
        let today = model.today
        model.readMovement = { date in LocalDay(date) == today ? DayMovement(steps: 10_000) : nil }
        await model.refreshMovement(days: 2)
        XCTAssertEqual(model.goals(on: today).kcal, 2299)
        model.addActivity(kind: .strength, minutes: 60, on: today) // 5 MET: 400 gross, 320 on top of resting
        XCTAssertEqual(model.goals(on: today).kcal, 2619)
        XCTAssertEqual(model.goals(on: today.adding(days: -1)).kcal, 2000)
    }

    func testGoalReachedFollowsTheFlexibleGoal() {
        let model = makeModel()
        eat(2450, daysAgo: 0, in: model)
        XCTAssertFalse(model.goalMet(on: model.today))
        model.movement[model.today.description] = DayMovement(steps: 10_000)
        XCTAssertTrue(model.goalMet(on: model.today))
    }

    func testOldGoalStaysUntilTheEverydayQuestionIsAnswered() {
        let model = makeModel(everyday: nil)
        model.movement[model.today.description] = DayMovement(steps: 10_000)
        XCTAssertFalse(model.hasFlexibleGoal)
        XCTAssertEqual(model.goals(on: model.today), base)
    }

    func testOldDaysSurviveLostHealthData() async {
        let model = makeModel()
        eat(2450, daysAgo: 10, in: model)
        let day = model.today.adding(days: -10)
        model.movement[day.description] = DayMovement(steps: 10_000)
        model.readMovement = { _ in nil }
        await model.refreshMovement(days: AppModel.settleAfterDays)
        model.movement = [:]
        XCTAssertTrue(model.goalMet(on: day))
    }

    func testNewGoalsNeverChangePastDays() {
        let model = makeModel(everyday: nil)
        eat(2000, daysAgo: 1, in: model)
        XCTAssertTrue(model.goalMet(on: model.today.adding(days: -1)))
        var goals = base
        goals.kcal = 3000
        model.update(goals: goals, profile: BodyProfile(everyday: .heavy))
        XCTAssertTrue(model.goalMet(on: model.today.adding(days: -1)))
    }
}
