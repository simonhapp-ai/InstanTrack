import XCTest
@testable import InstanTrackKit

final class PortionTests: XCTestCase {
    func testTwoPortionsAreNamedInThePlural() {
        XCTAssertEqual(Portion(name: "Portion", amount: 200).plural, "Portionen")
        XCTAssertEqual(Portion(name: "Glas", amount: 200).plural, "Gläser")
        XCTAssertEqual(Portion(name: "Stück", amount: 60).plural, "Stück")
    }

    func testADipOrDressingIsNotAWholePlate() throws {
        for name in ["Joghurt-Dip", "Joghurt-Dressing"] {
            let food = try XCTUnwrap(FoodLibrary.searchAll(name, known: [], limit: 10).first { $0.name == name }, name)
            XCTAssertEqual(food.defaultAmount, 60, name)
        }
    }

    func testTheSameFoodIsOfferedOnlyOnce() {
        let names = FoodLibrary.searchAll("Reis", known: [], limit: 40).map { $0.name.replacingOccurrences(of: ",", with: "").lowercased() }
        XCTAssertEqual(names.count, Set(names).count, "\(names)")
        XCTAssertEqual(FoodLibrary.searchAll("Reis poliert, gedämpft").first { $0.name == "Reis poliert, gedämpft" }?.defaultAmount, 180)
    }

    func testASauceIsSmallAndADishWithSauceIsAPlate() {
        func amounts(_ query: String, _ keep: (String) -> Bool) -> [(String, Double)] {
            FoodLibrary.searchAll(query, known: [], limit: 60).filter { $0.id.hasPrefix("bls:") && $0.category == .dish && keep($0.name) }.map { ($0.name, $0.defaultAmount) }
        }
        let sauces = amounts("Sahnesauce") { $0.hasPrefix("Joghurt-Sahnesauce") }, plates = amounts("Sahnesauce") { $0.contains("mit Sahnesauce") }
        XCTAssertFalse(sauces.isEmpty); XCTAssertFalse(plates.isEmpty)
        XCTAssertTrue(sauces.allSatisfy { $0.1 == 60 }, "\(sauces)")
        XCTAssertTrue(plates.allSatisfy { $0.1 >= 200 }, "\(plates)")
    }
}
