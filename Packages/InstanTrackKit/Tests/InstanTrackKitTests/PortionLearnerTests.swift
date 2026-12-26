import XCTest
@testable import InstanTrackKit

final class PortionLearnerTests: XCTestCase {
    private func food(_ name: String) -> FoodItem { FoodLibrary.exactMatch(name)! }

    private func corrected(_ name: String, from guess: Double, to amount: Double) -> LoggedFood {
        LoggedFood(food: food(name), amount: amount, origin: .photo, estimate: AmountEstimate(grams: guess))
    }

    func testWithoutHistoryAClearAmountIsTakenAsItIs() {
        let entry = PortionLearner().entry(for: food("Reis"), grams: 140, low: 120, high: 170)
        XCTAssertEqual(entry.amount, 140)
        XCTAssertFalse(entry.isUnsure)
        XCTAssertTrue(entry.amountIsEstimate)
    }

    func testCorrectionsMoveTheNextEstimateStepByStep() {
        let one = PortionLearner(history: [corrected("Reis", from: 100, to: 200)])
        let three = PortionLearner(history: Array(repeating: corrected("Reis", from: 100, to: 200), count: 3))
        let first = one.entry(for: food("Reis"), grams: 100, low: nil, high: nil).amount
        let third = three.entry(for: food("Reis"), grams: 100, low: nil, high: nil).amount
        XCTAssertEqual(first, 141)
        XCTAssertEqual(third, 168)
        XCTAssertEqual(three.entry(for: food("Banane"), grams: 100, low: nil, high: nil).amount, 100, "only this food")
        // The AI's own number stays, so the next correction is measured against it and not against our adjusted one.
        XCTAssertEqual(three.entry(for: food("Reis"), grams: 100, low: nil, high: nil).estimate?.grams, 100)
    }

    func testOneOddEntryCannotBreakTheEstimates() {
        let learner = PortionLearner(history: Array(repeating: corrected("Reis", from: 10, to: 2000), count: 5))
        XCTAssertEqual(learner.factor(for: food("Reis")), 2)
    }

    func testHardToSeeTakesYourUsualAmountInsideTheRange() {
        let history = [150.0, 160, 170].map { LoggedFood(food: food("Reis"), amount: $0, origin: .search) }
        let learner = PortionLearner(history: history)
        let entry = learner.entry(for: food("Reis"), grams: 200, low: 100, high: 300)
        XCTAssertEqual(entry.amount, 160)
        XCTAssertTrue(entry.isUnsure)
        XCTAssertEqual(entry.amountText, "≈ 160 g (100–300)")
        XCTAssertEqual(learner.entry(for: food("Reis"), grams: 40, low: 20, high: 60).amount, 40, "the photo shows clearly less")
    }

    func testAStandardPortionNeverReplacesTheAIsAmount() {
        let eggs = PortionLearner().entry(for: food("Rührei"), grams: 210, low: 120, high: 300)
        XCTAssertEqual(eggs.amount, 210)
        XCTAssertTrue(eggs.isUnsure)
    }

    func testEstimatesThatWereNeverCheckedTeachNothing() {
        let unchecked = LoggedFood(food: food("Reis"), amount: 300, amountIsEstimate: true, origin: .photo, estimate: AmountEstimate(grams: 300))
        let learner = PortionLearner(history: [unchecked, unchecked])
        XCTAssertNil(learner.usualAmount(of: food("Reis")))
        XCTAssertEqual(learner.factor(for: food("Reis")), 1)
    }

    func testEveryLibraryRowLoads() throws {
        // One bad row would empty the whole library.
        XCTAssertGreaterThanOrEqual(FoodLibrary.foods.count, 144)
        XCTAssertEqual(Set(FoodLibrary.foods.map(\.id)).count, FoodLibrary.foods.count)
        for food in FoodLibrary.foods { XCTAssertNotNil(FoodLibrary.exactMatch(food.name), food.name) }
    }

    func testOldEntriesWithoutEstimateStillLoad() throws {
        var object = try JSONSerialization.jsonObject(with: JSONEncoder().encode(corrected("Reis", from: 1, to: 2))) as! [String: Any]
        object["estimate"] = nil
        let old = try JSONDecoder().decode(LoggedFood.self, from: JSONSerialization.data(withJSONObject: object))
        XCTAssertNil(old.estimate)
    }

    func testPreparationIsNotLostToTheLeanLibraryFood() {
        func match(_ name: String, _ kcal: Double, _ p: Double?, _ c: Double?, _ f: Double?) -> String? {
            FoodLibrary.match(name, estimate: Nutrients(kcal: kcal, protein: p, carbs: c, fat: f))?.id
        }
        // Real answer for crispy chicken on a curry plate.
        XCTAssertEqual(match("Hähnchen", 250, 25, 10, 12), "lib:backhaehnchen")
        XCTAssertEqual(match("Hähnchen", 150, 30, 0, 4), "lib:haehnchen")
        // No fried salmon in the library: the AI's estimate stays.
        XCTAssertNil(match("Lachs", 300, 18, 12, 20))
        // Values that contradict themselves, belong to the whole portion or to dry rice never beat the library.
        XCTAssertEqual(match("Hähnchen", 250, 5, 5, 2), "lib:haehnchen")
        XCTAssertEqual(match("Hähnchen", 250, nil, nil, nil), "lib:haehnchen")
        XCTAssertEqual(match("Hähnchen", 375, 38, 15, 18), "lib:haehnchen")
        XCTAssertEqual(match("Reis", 350, 7, 78, 1), "lib:reis")
    }
}
