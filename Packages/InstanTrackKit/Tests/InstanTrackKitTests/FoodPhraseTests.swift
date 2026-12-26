import XCTest
@testable import InstanTrackKit

final class FoodPhraseTests: XCTestCase {
    private let apple = FoodItem(id: "a", name: "Apfel", per100: Nutrients(kcal: 52), portions: [Portion(name: "Stück", amount: 125)], source: .library)
    private let milk = FoodItem(id: "m", name: "Milch", unit: .milliliter, per100: Nutrients(kcal: 64), portions: [Portion(name: "Glas", amount: 200)], source: .library)

    private func check(_ text: String, _ name: String, _ amount: Double?, _ food: FoodItem, line: UInt = #line) {
        let phrase = FoodPhrase(text)
        XCTAssertEqual(phrase.name, name, line: line)
        XCTAssertEqual(phrase.amount(for: food), amount, line: line)
    }

    func testAmountsAreUnderstoodInFrontAndBehind() {
        check("Apfel", "Apfel", nil, apple)
        check("2 Äpfel", "Äpfel", 250, apple)
        check("zwei Äpfel", "Äpfel", 250, apple)
        check("ein Apfel", "Apfel", 125, apple)
        check("halber Apfel", "Apfel", 62.5, apple)
        check("200 g Apfel", "Apfel", 200, apple)
        check("200g Apfel", "Apfel", 200, apple)
        check("Apfel 80g", "Apfel", 80, apple)
        check("0,5 l Milch", "Milch", 500, milk)
        check("2 Gläser Milch", "Milch", 400, milk)
        check("Milch 1 EL", "Milch", 15, milk)
        check("150 Apfel", "Apfel", 150, apple)
        check("3 Riegel", "Riegel", 300, FoodItem(id: "r", name: "Riegel", per100: Nutrients(), source: .library))
    }

    func testNumbersThatBelongToTheNameAreNoAmount() {
        check("7 Up", "Up", nil, FoodItem(id: "u", name: "7 Up", per100: Nutrients(), source: .openFoodFacts))
        check("Milch 1,5 %", "Milch 1,5 %", nil, milk)
        check("1,5 % Milch", "1,5 % Milch", nil, milk)
        // Still typing: nothing disappears.
        check("200 g", "200 g", nil, apple)
        check("ein", "ein", nil, apple)
        check("", "", nil, apple)
    }

    func testOwnFoodReplacesItselfAndWinsOnlyForItsName() {
        let first = FoodItem.own(name: " omas Auflauf ", per100: Nutrients(kcal: 150))
        XCTAssertEqual(first.name, "Omas Auflauf")
        XCTAssertEqual(first.source, .custom)
        XCTAssertNil(first.per100.protein)
        XCTAssertEqual(FoodItem.own(name: first.name, per100: Nutrients(kcal: 170), base: first).id, first.id)

        let rice = FoodLibrary.identify("Reis")!
        let mine = FoodItem.own(name: rice.name, per100: Nutrients(kcal: 111), base: rice)
        XCTAssertEqual(mine.portions, rice.portions)
        XCTAssertEqual(FoodLibrary.identify("Reis", known: [mine])?.per100.kcal, 111)

        let roll = FoodItem.own(name: "Brötchen", per100: Nutrients(kcal: 1))
        XCTAssertNotEqual(FoodLibrary.identify("Brot", known: [roll])?.id, roll.id)
    }
}
