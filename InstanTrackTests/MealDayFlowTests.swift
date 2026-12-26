import XCTest
import InstanTrackKit
@testable import InstanTrack

/// Meal and day are chosen when sending; three meals make a flame; what is added later changes none.
@MainActor
final class MealDayFlowTests: XCTestCase {
    private func makeModel(hour: Int, minute: Int = 5) -> AppModel {
        let model = AppModel(store: LocalStore(fileName: "test-\(UUID().uuidString).json"), data: AppData())
        setTime(hour, minute, in: model)
        return model
    }

    private func setTime(_ hour: Int, _ minute: Int = 5, day: Int = 8, in model: AppModel) {
        let date = Calendar.current.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour, minute: minute))!
        model.now = { date }
    }

    private func send(_ slot: DaySlot? = nil, in model: AppModel, to ids: [UUID] = []) {
        model.addToDraft([DemoData.item("banane", 120)!])
        if let slot { model.chosenSlot = slot }
        model.sendDraft(to: ids)
    }

    func testThreeChosenMealsLightTheFlameWhateverWasEaten() throws {
        // All three at 8 in the evening, with one banana each: far from any goal.
        let model = makeModel(hour: 20)
        model.addDemoFriends()
        let lea = try XCTUnwrap(model.friends.first)
        model.mutate { $0.friendDays[lea.id] = [model.today.description: PersonDay(sentSlots: Set(DaySlot.allCases))] }
        for slot in DaySlot.allCases { send(slot, in: model, to: [lea.id]) }
        XCTAssertFalse(model.goalMet(on: model.today))
        XCTAssertTrue(model.flame(for: lea).todayComplete)
        XCTAssertEqual(model.flame(for: lea).count, 1)
        // One more snack changes nothing.
        send(.midday, in: model, to: [lea.id])
        XCTAssertEqual(model.flame(for: lea).count, 1)
        XCTAssertEqual(model.meals(on: model.today).map(\.slot), [.morning, .midday, .midday, .evening])
    }

    func testAddingLaterFillsTheDiaryButNoFlame() throws {
        let model = makeModel(hour: 9)
        model.addDemoFriends()
        let lea = try XCTUnwrap(model.friends.first)
        let messages = model.data.messages.count
        let yesterday = model.today.adding(days: -1)
        model.startMeal(.evening, on: yesterday)
        XCTAssertEqual(model.tab, .capture)
        XCTAssertTrue(model.isAddingLater)
        send(in: model, to: [lea.id])

        let meal = try XCTUnwrap(model.meals(on: yesterday).first)
        XCTAssertEqual(meal.slot, .evening)
        XCTAssertTrue(meal.sentTo.isEmpty)
        XCTAssertEqual(meal.whenText, "nachgetragen")
        XCTAssertTrue(model.meals(on: model.today).isEmpty)
        XCTAssertEqual(model.data.messages.count, messages, "nobody gets old meals")
        XCTAssertNil(model.myDays(for: lea.id)[yesterday])
        XCTAssertEqual(model.diaryStreak, 0)
        // The next plate is for now again.
        XCTAssertEqual(model.mealDay, model.today)
        XCTAssertEqual(model.mealSlot, .morning)
    }

    func testDinnerAfterMidnightStillCountsForTheEvening() throws {
        let model = makeModel(hour: 0, minute: 45)
        model.addDemoFriends()
        let lea = try XCTUnwrap(model.friends.first)
        let yesterday = model.today.adding(days: -1)
        XCTAssertEqual(model.mealDay, yesterday)
        XCTAssertEqual(model.mealSlot, .evening)
        XCTAssertFalse(model.isAddingLater)
        send(in: model, to: [lea.id])
        XCTAssertEqual(model.myDays(for: lea.id), [yesterday: PersonDay(sentSlots: [.evening])])
        XCTAssertTrue(model.meals(on: model.today).isEmpty)
    }

    func testAPastDaySuggestsTheMissingMealAndTheFutureIsClosed() {
        let model = makeModel(hour: 9)
        let day = model.today.adding(days: -3)
        for slot in [DaySlot.morning, .evening] { model.startMeal(slot, on: day); send(in: model) }
        model.chooseDay(day)
        XCTAssertEqual(model.mealSlot, .midday)
        model.chooseDay(model.today.adding(days: 2))
        XCTAssertEqual(model.mealDay, model.today)
        // Leaving with an empty plate forgets the choice.
        model.startMeal(.midday, on: day)
        model.tab = .diary
        XCTAssertNil(model.chosenDay)
        XCTAssertNil(model.chosenSlot)
    }

    func testADeletedMealComesBackAsItWas() throws {
        let model = makeModel(hour: 13)
        let photo = try XCTUnwrap(PhotoStore.save(DemoData.previewPhoto()))
        model.draftPhoto = nil
        send(.midday, in: model)
        var meal = try XCTUnwrap(model.meals(on: model.today).first)
        meal.photoFile = photo
        model.updateMeal(meal)

        model.deleteMeal(meal.id)
        XCTAssertTrue(model.meals(on: model.today).isEmpty)
        XCTAssertNotNil(model.deletedMeal)
        model.undoDelete()
        XCTAssertEqual(model.meals(on: model.today), [meal])
        XCTAssertNotNil(PhotoStore.image(photo))

        // The offer ends with the toast – then the photo is gone too.
        model.deleteMeal(meal.id)
        model.toast = nil
        XCTAssertNil(model.deletedMeal)
        XCTAssertNil(PhotoStore.image(photo))
        model.undoDelete()
        XCTAssertTrue(model.meals(on: model.today).isEmpty)
    }

    func testWithoutAppleHealthTheGoalAssumesANormalDay() {
        let model = makeModel(hour: 12)
        model.mutate { $0.profile = BodyProfile(sex: .female, age: 30, heightCm: 165, weightKg: 68, everyday: .sitting, goal: .lose) }
        XCTAssertTrue(model.budget(on: model.today).stepsAreEstimate)
        XCTAssertGreaterThan(model.goals(on: model.today).kcal, model.goals.kcal)
        // Yesterday had steps: Health works, so nothing is assumed for today.
        model.movement[model.today.adding(days: -1).description] = DayMovement(steps: 4_000)
        XCTAssertFalse(model.budget(on: model.today).stepsAreEstimate)
        XCTAssertEqual(model.goals(on: model.today).kcal, model.goals.kcal)
    }
}
