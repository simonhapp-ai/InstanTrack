import XCTest
@testable import InstanTrackKit

/// The Bundeslebensmittelschlüssel in the app: complete, found by everyday and AI names, never the wrong food.
final class FoodTableTests: XCTestCase {
    private func found(_ name: String, _ kcal: Double? = nil) -> FoodItem? { FoodLibrary.identify(name, estimate: Nutrients(kcal: kcal)) }

    func testTheWholeTableIsThere() throws {
        XCTAssertEqual(FoodTable.count, 7140)
        let oats = try XCTUnwrap(FoodTable.food(id: "bls:C133000"))
        XCTAssertEqual(oats.name, "Hafer Flocken")
        XCTAssertEqual(oats.per100.kcal, 348)
        XCTAssertEqual(oats.per100.protein, 13.2)
        XCTAssertEqual(oats.per100.fat, 6.65)
        XCTAssertGreaterThan(oats.per100.micros.count, 15)
        XCTAssertEqual(oats.source, .table)
        XCTAssertNil(FoodTable.food(id: "bls:nope"))
    }

    func testUnitsOfTheMicronutrients() throws {
        // Orange juice: vitamin C in mg, folate in µg; B6 comes in µg and must arrive in mg.
        let juice = try XCTUnwrap(FoodLibrary.food(id: "lib:orangensaft")).per100.micros
        XCTAssertEqual(try XCTUnwrap(juice[.vitaminC]), 40, accuracy: 20)
        let banana = try XCTUnwrap(FoodLibrary.food(id: "lib:banane")).per100.micros
        XCTAssertEqual(try XCTUnwrap(banana[.vitaminB6]), 0.35, accuracy: 0.2)
        XCTAssertEqual(try XCTUnwrap(banana[.potassium]), 360, accuracy: 60)
    }

    func testEverydayFoodsTakeTheirValuesFromTheTable() {
        let own = FoodLibrary.foods.filter { $0.source == .library }.map(\.id)
        XCTAssertLessThanOrEqual(own.count, 15, "\(own)")
        for food in FoodLibrary.foods { XCTAssertTrue(food.per100.hasCoreValues, food.name) }
    }

    func testNamesAnAIUsesAreFound() {
        let names: [(String, Double)] = [
            ("Rührei", 150), ("Kartoffelgratin", 150), ("Lasagne", 160), ("Schweineschnitzel paniert", 250), ("Bratkartoffel", 170), ("Kartoffelpuffer", 200),
            ("Linsensuppe", 70), ("Gulasch", 120), ("Frikadelle", 250), ("Sauerkraut", 20), ("Käsespätzle", 200), ("Cheddar", 400), ("Hüttenkäse", 100),
            ("Tomatensoße", 50), ("Kabeljau", 85), ("Forelle", 120), ("Apfelsaft", 45), ("Haselnuss", 630), ("Rucola", 25), ("Bulgur", 120), ("Roggenbrot", 220),
            ("Zimtschnecke", 350), ("Grießbrei", 110), ("Griechischer Salat", 100), ("Garnele gebraten", 120), ("Sojadrink", 40), ("Ei gebraten", 200),
            ("Süßkartoffel gebacken", 130), ("Nektarine", 44), ("Kohlrabi", 27), ("Leberkäse", 290), ("Nudeln mit Tomatensoße", 130),
        ]
        for (name, kcal) in names { XCTAssertNotNil(found(name, kcal), name) }
    }

    func testPreparationAndEnergyChooseTheRow() {
        XCTAssertEqual(found("Bulgur", 120)?.name, "Bulgur (Hartweizen) gekocht")
        XCTAssertEqual(found("Bulgur", 350)?.name.contains("roh"), true)
        XCTAssertGreaterThan(found("Süßkartoffel frittiert", 280)?.per100.kcal ?? 0, 250)
    }

    func testRatherNoRowThanTheWrongOne() {
        for (name, kcal) in [("Lachs-Nigiri", 160.0), ("Rahmsoße", 120), ("Getränk", 40), ("Spinatlasagne", 140), ("Fantasiegericht", 100), ("Currysoße mit Kokosmilch", 130)] {
            XCTAssertNil(found(name, kcal), name)
        }
        // Offal or a cream soup is not what "Ente" or "Sellerie" means.
        XCTAssertNil(found("Ente", 300))
        XCTAssertNil(found("Sellerie", 90))
    }

    func testYourProductsWinOverTheTableAndOldEstimatesDoNot() {
        let product = FoodItem(id: "off:1", name: "Roggenbrot", per100: Nutrients(kcal: 199), source: .openFoodFacts)
        let old = FoodItem(id: "ai:roggenbrot", name: "Roggenbrot", per100: Nutrients(kcal: 260), source: .aiEstimate)
        XCTAssertEqual(FoodLibrary.identify("Roggenbrot", known: [product])?.id, "off:1")
        XCTAssertEqual(FoodLibrary.identify("Roggenbrot", known: [old])?.source, .table)
    }

    func testSearchShowsTheObviousFirstAndTheTableAfterIt() {
        func names(_ query: String) -> [String] { FoodLibrary.searchAll(query).map(\.name) }
        XCTAssertEqual(names("apfel").first, "Apfel")
        XCTAssertEqual(names("käse").first, "Schnittkäse")
        XCTAssertEqual(names("cheddar").first, "Cheddar")
        XCTAssertEqual(names("hähnchen").first, "Hähnchenbrust")
        XCTAssertTrue(names("kohlrabi").contains("Kohlrabi roh"))
        XCTAssertFalse(names("kartoffel gebraten").prefix(3).contains { $0.contains("Bacon") })
        XCTAssertTrue(names("xylophon").isEmpty)
        XCTAssertEqual(Set(FoodLibrary.searchAll("reis").map(\.id)).count, FoodLibrary.searchAll("reis").count)
    }

    func testSpokenTextWithoutAIUsesTheTableToo() {
        let parsed = FoodTextParser.parse("200 g Kohlrabi und zwei Scheiben Roggenbrot")
        XCTAssertEqual(parsed.map { $0.food?.source }, [.table, .table])
        XCTAssertEqual(parsed.map(\.amount), [200, 100])
        XCTAssertEqual(FoodTextParser.parse("Hähnchen und Brokkoli ungefähr 300 g Reis").last?.amount, 300)
        XCTAssertEqual(FoodTextParser.parse("Eine Banane. Ein Apfel.").compactMap { $0.food?.name }.count, 2)
        XCTAssertEqual(FoodTextParser.parse("1.5 Liter Wasser").first?.amount, 1500)
    }

    func testSearchingIsFast() {
        FoodTable.warmUp()
        let start = ContinuousClock.now
        for query in ["j", "jo", "joghurt", "kartoffel gebraten"] { _ = FoodLibrary.searchAll(query) }
        XCTAssertLessThan(ContinuousClock.now - start, .seconds(1))
    }
}
