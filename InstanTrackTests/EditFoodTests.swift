import XCTest
import InstanTrackKit
@testable import InstanTrack

@MainActor
final class EditFoodTests: XCTestCase {
    private func model() -> AppModel {
        AppModel(store: LocalStore(fileName: "test-\(UUID().uuidString).json"), data: AppData())
    }

    func testAddingByHandTakesTheTypedThenTheUsualThenThePortion() throws {
        let model = model(), apple = try XCTUnwrap(FoodLibrary.identify("Apfel"))
        XCTAssertEqual(model.entry(for: apple).amount, apple.defaultAmount)
        XCTAssertTrue(model.entry(for: apple).amountIsEstimate)
        XCTAssertEqual(model.entry(for: apple, typed: "90 g Apfel").amount, 90)
        XCTAssertFalse(model.entry(for: apple, typed: "90 g Apfel").amountIsEstimate)
        for _ in 0..<2 {
            model.addToDraft([LoggedFood(food: apple, amount: 210, origin: .search)])
            model.sendDraft(to: [])
        }
        XCTAssertEqual(model.entry(for: apple).amount, 210)
    }

    func testOwnValuesAreRememberedAndNeverOverwrittenByAnOldMeal() async throws {
        let model = model()
        let old = FoodItem.own(name: "Omas Auflauf", per100: Nutrients(kcal: 150))
        model.addToDraft([LoggedFood(food: old, amount: 300, origin: .search), LoggedFood(food: old, amount: 50, origin: .search)])
        model.sendDraft(to: [])

        let new = FoodItem.own(name: old.name, per100: Nutrients(kcal: 180), base: old)
        let entry = LoggedFood(food: old, amount: 100, origin: .search)
        model.addToDraft([entry])
        var changed = entry
        changed.food = new
        model.updateDraft(changed)
        XCTAssertEqual(model.data.knownFoods.filter { $0.id == new.id }, [new])

        var meal = try XCTUnwrap(model.data.meals.first)
        meal.items.removeLast()
        model.updateMeal(meal)
        XCTAssertEqual(model.data.knownFoods.filter { $0.id == new.id }, [new])
        XCTAssertEqual(model.data.meals.first?.items.first?.food.per100.kcal, 150, "what was eaten stays as it was")
        let found = await model.searchLocal("omas")
        XCTAssertEqual(found.first?.per100.kcal, 180)

        // The AI names it: your values count.
        let seen = FoodResolver.resolve([RecognizedFood(name: "Omas Auflauf", grams: 200, kcalPer100: 90)], known: model.data.knownFoods, origin: .photo)
        XCTAssertEqual(seen.first?.nutrients.kcal, 360)
    }
}
