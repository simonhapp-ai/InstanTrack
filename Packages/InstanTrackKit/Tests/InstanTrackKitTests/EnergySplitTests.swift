import XCTest
@testable import InstanTrackKit

final class EnergySplitTests: XCTestCase {
    func testThePartsAreSharesOfTheMealAndAddUpTo100() throws {
        let split = try XCTUnwrap(EnergySplit(kcal: 640, protein: 41, carbs: 70, fat: 22))
        XCTAssertEqual(split.shares.map(\.part), [.protein, .carbs, .fat], "4 % rest is only rounding")
        XCTAssertEqual(split.shares.map(\.percent).reduce(0, +), 100)
        XCTAssertEqual(split.shares.map(\.fraction).reduce(0, +), 1, accuracy: 0.0001)
        XCTAssertEqual(split.shares[2].percent, 31, "22 g fat = 198 of 642 kcal")
        for (p, c, f) in [(1.0, 1.0, 1.0), (33, 33, 33), (0.4, 80, 7), (0, 0, 12)] {
            XCTAssertEqual(EnergySplit(kcal: nil, protein: p, carbs: c, fat: f)?.shares.map(\.percent).reduce(0, +), 100)
        }
    }

    func testAlcoholAndUnknownValuesAreARestOfTheirOwn() throws {
        let beer = try XCTUnwrap(EnergySplit(kcal: 210, protein: 2.5, carbs: 15, fat: 0))
        XCTAssertEqual(beer.shares.last?.part, .other)
        XCTAssertEqual(beer.shares.last?.percent, 67)
        XCTAssertFalse(beer.isIncomplete)
        let half = try XCTUnwrap(EnergySplit(kcal: 400, protein: 20, carbs: nil, fat: nil))
        XCTAssertTrue(half.isIncomplete)
        XCTAssertNil(half.shares[1].grams, "unknown is never shown as 0 g")
        XCTAssertNil(EnergySplit(kcal: 400, protein: nil, carbs: nil, fat: nil))
        XCTAssertNil(EnergySplit(kcal: 0, protein: 0, carbs: 0, fat: 0))
    }
}

final class FoodEmojiTests: XCTestCase {
    func testTheEndOfAWordDecides() {
        for (name, emoji) in ["Apfelkuchen": "🍰", "Kartoffelsuppe": "🍲", "Hähnchenbrustfilet": "🍗", "Rote Trauben": "🍇", "Bananen": "🍌", "Eier": "🥚",
                              "Schweinefleisch": "🥩", "Hähnchenfleisch": "🍗", "Rotwein": "🍷", "Schwein": "🥩", "Vanilleeis": "🍨", "Milchreis": "🍚",
                              "Nudeln mit Tomaten": "🍝", "Süßkartoffeln": "🍠", "Erdnussbutter": "🥜", "Reiswaffeln": "🍘", "Walnüsse": "🌰",
                              "Kidneybohnen": "🫘", "Orangensaft": "🧃", "Rührei": "🍳", "Schafskäse": "🧀"] {
            XCTAssertEqual(FoodEmoji.find(name), emoji, name)
        }
    }

    func testNothingIsBetterThanAWrongPicture() {
        for name in ["Quitte", "Seitan", "Rote Bete", "Tofu", "Himbeeren", "Rapsöl", "Preiselbeeren", "Couscous"] { XCTAssertNil(FoodEmoji.find(name), name) }
        XCTAssertEqual(FoodEmoji.initials("Rote Bete"), "Ro")
        XCTAssertEqual(FoodEmoji.initials("öko-Tofu"), "Ök")
        XCTAssertNil(FoodEmoji.shown("🟣", name: "Pflaume"))
        XCTAssertEqual(FoodEmoji.shown("🛒", name: "Milka Schokolade"), "🍫")
        XCTAssertEqual(FoodEmoji.shown("🥣", name: "Quitte"), "🥣")
        // The big table: no apple for a quince, no broccoli for artichokes.
        for (query, wrong) in [("Quitte roh", "🍎"), ("Artischocke roh", "🥦")] {
            guard let food = FoodTable.search(query, limit: 1).first?.food else { XCTFail(query); continue }
            XCTAssertNotEqual(food.emoji, wrong, food.name)
        }
    }
}
