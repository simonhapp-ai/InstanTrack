import XCTest
@testable import InstanTrackKit

final class NutritionTests: XCTestCase {
    func testCalculateDailyNutritionSumsOnlyThatDay() {
        let userId = UUID()
        let today = Fixtures.date(26, hour: 12)
        let entries = [
            FoodEntry(userId: userId, name: "Oats", amount: 100, unit: "g",
                      values: NutritionValues(calories: 1200, protein: 90, carbs: 130, fat: 30), consumedAt: Fixtures.date(26, hour: 8)),
            FoodEntry(userId: userId, name: "Dinner", amount: 1, unit: "serving",
                      values: NutritionValues(calories: 1150, protein: 75, carbs: 100, fat: 40), consumedAt: Fixtures.date(26, hour: 19)),
            FoodEntry(userId: userId, name: "Yesterday", amount: 1, unit: "serving",
                      values: NutritionValues(calories: 999, protein: 9, carbs: 9, fat: 9), consumedAt: Fixtures.date(25, hour: 19)),
            FoodEntry(userId: userId, name: "Deleted", amount: 1, unit: "serving",
                      values: NutritionValues(calories: 500, protein: 5, carbs: 5, fat: 5), consumedAt: Fixtures.date(26, hour: 10),
                      deletedAt: Fixtures.date(26, hour: 11)),
        ]
        let totals = NutritionCalculator.calculateDailyNutrition(entries: entries, on: today, calendar: Fixtures.calendar)
        XCTAssertEqual(totals.calories, 2350)
        XCTAssertEqual(totals.protein, 165)
        XCTAssertEqual(totals.carbs, 230)
        XCTAssertEqual(totals.fat, 70)
        XCTAssertEqual(totals.entryCount, 2)
        XCTAssertTrue(totals.isComplete)
    }

    func testUnknownValuesAreNotInvented() {
        let entry = FoodEntry(userId: UUID(), name: "Skyr", amount: 250, unit: "g",
                              values: NutritionValues(calories: 155, protein: nil), consumedAt: Fixtures.date(26))
        let totals = NutritionCalculator.calculateDailyNutrition(entries: [entry], on: Fixtures.date(26), calendar: Fixtures.calendar)
        XCTAssertEqual(totals.calories, 155)
        XCTAssertEqual(totals.protein, 0)
        XCTAssertEqual(totals.entriesWithUnknownValues, 1)
        XCTAssertFalse(totals.isComplete)
    }

    func testScalingPer100g() {
        let values = NutritionCalculator.values(per100g: NutritionValues(calories: 62, protein: 11, carbs: 4, fat: nil), amount: 250)
        XCTAssertEqual(values.calories, 155)
        XCTAssertEqual(values.protein, 27.5)
        XCTAssertEqual(values.carbs, 10)
        XCTAssertNil(values.fat)
    }

    func testServingSizeParsing() {
        XCTAssertEqual(FoodProduct.parseGrams("30 g"), 30)
        XCTAssertEqual(FoodProduct.parseGrams("1 scoop (30g)"), 30)
        XCTAssertEqual(FoodProduct.parseGrams("250 ml"), 250)
        XCTAssertNil(FoodProduct.parseGrams("1 piece"))
    }
}

final class RollingAverageTests: XCTestCase {
    func testSevenDayAverage() {
        let values = [80.4, 80.6, 80.5, 80.8, 80.6]
        let points = values.enumerated().map { WeightPoint(date: Fixtures.date(20 + $0.offset, hour: 7), value: $0.element) }
        let averages = RollingAverage.calculateRollingAverage(points, calendar: Fixtures.calendar)
        XCTAssertEqual(averages.count, 5)
        XCTAssertEqual(averages.first?.value ?? 0, 80.4, accuracy: 0.0001)
        XCTAssertEqual(averages.last?.value ?? 0, 80.58, accuracy: 0.0001)
    }

    func testWindowDropsOldValues() {
        let points = [
            WeightPoint(date: Fixtures.date(1), value: 90),
            WeightPoint(date: Fixtures.date(20), value: 80),
            WeightPoint(date: Fixtures.date(21), value: 82),
        ]
        let averages = RollingAverage.calculateRollingAverage(points, calendar: Fixtures.calendar)
        XCTAssertEqual(averages.last?.value ?? 0, 81, accuracy: 0.0001)
    }

    func testMultipleMeasurementsPerDayAreAveraged() {
        let points = [
            WeightPoint(date: Fixtures.date(20, hour: 7), value: 80),
            WeightPoint(date: Fixtures.date(20, hour: 21), value: 81),
        ]
        XCTAssertEqual(RollingAverage.dailyValues(points, calendar: Fixtures.calendar).first?.value ?? 0, 80.5, accuracy: 0.0001)
    }

    func testSummaryTrend() throws {
        let points = (0..<14).map { WeightPoint(date: Fixtures.date(10 + $0, hour: 7), value: 80 + Double($0) * 0.1) }
        let summary = try XCTUnwrap(RollingAverage.summary(points, calendar: Fixtures.calendar))
        XCTAssertEqual(summary.current, 81.3, accuracy: 0.0001)
        XCTAssertEqual(summary.weeklyTrend ?? 0, 0.7, accuracy: 0.0001)
    }
}

final class InputParserTests: XCTestCase {
    func testSetInputVariants() {
        XCTAssertEqual(SetInputParser.parse("80 x 10")?.weight, 80)
        XCTAssertEqual(SetInputParser.parse("80 x 10")?.reps, 10)
        XCTAssertEqual(SetInputParser.parse("80kg x 10")?.unit, .kg)
        XCTAssertEqual(SetInputParser.parse("80 kg 10")?.reps, 10)
        XCTAssertEqual(SetInputParser.parse("82,5×8")?.weight, 82.5)
        XCTAssertEqual(SetInputParser.parse("100 lbs x 5")?.unit, .lb)
        XCTAssertEqual(SetInputParser.parse("80 X 10 reps")?.reps, 10)
        XCTAssertNil(SetInputParser.parse("bench press"))
        XCTAssertNil(SetInputParser.parse("80"))
        XCTAssertNil(SetInputParser.parse("80 x 0"))
    }

    func testSimpleFoodTextParser() {
        let items = SimpleFoodTextParser.parse("Hab gerade 250g Skyr, eine Banane und 30 g Whey gegessen.")
        XCTAssertEqual(items, [
            FoodParseItem(name: "Skyr", quantity: 250, unit: .g),
            FoodParseItem(name: "Banane", quantity: 1, unit: .piece),
            FoodParseItem(name: "Whey", quantity: 30, unit: .g),
        ])
    }

    func testSimpleFoodTextParserEnglish() {
        let items = SimpleFoodTextParser.parse("2 eggs, 2 slices toast and 30g peanut butter")
        XCTAssertEqual(items, [
            FoodParseItem(name: "eggs", quantity: 2, unit: .piece),
            FoodParseItem(name: "toast", quantity: 2, unit: .slice),
            FoodParseItem(name: "peanut butter", quantity: 30, unit: .g),
        ])
    }

    func testBarcodeValidation() {
        XCTAssertTrue(BarcodeValidator.isValidGTIN("4006381333931"))   // EAN-13
        XCTAssertTrue(BarcodeValidator.isValidGTIN("73513537"))        // EAN-8
        XCTAssertTrue(BarcodeValidator.isValidGTIN("036000291452"))    // UPC-A
        XCTAssertFalse(BarcodeValidator.isValidGTIN("4006381333932"))  // wrong check digit
        XCTAssertFalse(BarcodeValidator.isValidGTIN("12345"))
        XCTAssertFalse(BarcodeValidator.isValidGTIN("40063813339a1"))
    }
}

final class GeminiValidationTests: XCTestCase {
    private func data(_ json: String) -> Data { Data(json.utf8) }

    func testValidFoodParse() throws {
        let items = try GeminiResponseValidator.validateFoodParse(data("""
        {"success": true, "task": "food_parse", "result": {"items": [
          {"name": "Ei", "quantity": 2, "unit": "piece"},
          {"name": "Toast", "quantity": 2, "unit": "slices"},
          {"name": "Erdnussbutter", "amount": 30, "unit": "g"}
        ]}}
        """))
        XCTAssertEqual(items.count, 3)
        XCTAssertEqual(items[1].unit, .slice)
        XCTAssertEqual(items[2].quantity, 30)
    }

    func testMalformedJSON() {
        XCTAssertThrowsError(try GeminiResponseValidator.validateFoodParse(data("{not json"))) {
            XCTAssertEqual($0 as? GeminiValidationError, .malformedJSON)
        }
        XCTAssertThrowsError(try GeminiResponseValidator.validateFoodParse(data("[1,2]"))) {
            XCTAssertEqual($0 as? GeminiValidationError, .malformedJSON)
        }
    }

    func testMissingFields() {
        XCTAssertThrowsError(try GeminiResponseValidator.validateFoodParse(data(#"{"success": true}"#))) {
            XCTAssertEqual($0 as? GeminiValidationError, .missingField("result"))
        }
        XCTAssertThrowsError(try GeminiResponseValidator.validateFoodParse(data(#"{"success": true, "result": {}}"#))) {
            XCTAssertEqual($0 as? GeminiValidationError, .missingField("items"))
        }
        XCTAssertThrowsError(try GeminiResponseValidator.validateFoodParse(data(
            #"{"success": true, "result": {"items": [{"quantity": 1, "unit": "g"}]}}"#
        ))) {
            XCTAssertEqual($0 as? GeminiValidationError, .missingField("items[0].name"))
        }
        XCTAssertThrowsError(try GeminiResponseValidator.validateFoodParse(data(
            #"{"success": true, "result": {"items": [{"name": "Skyr", "unit": "g"}]}}"#
        ))) {
            XCTAssertEqual($0 as? GeminiValidationError, .missingField("items[0].quantity"))
        }
    }

    func testInvalidValues() {
        let cases = [
            #"{"items": [{"name": "Skyr", "quantity": -1, "unit": "g"}]}"#,
            #"{"items": [{"name": "Skyr", "quantity": 99999, "unit": "g"}]}"#,
            #"{"items": [{"name": "Skyr", "quantity": true, "unit": "g"}]}"#,
            #"{"items": [{"name": "Skyr", "quantity": 1, "unit": "bucket"}]}"#,
            #"{"items": [{"name": "", "quantity": 1, "unit": "g"}]}"#,
            #"{"items": "Skyr"}"#,
        ]
        for json in cases {
            XCTAssertThrowsError(try GeminiResponseValidator.validateFoodParse(data(json)), json) { error in
                guard case .invalidValue = error as? GeminiValidationError else {
                    return XCTFail("Expected invalidValue for \(json), got \(error)")
                }
            }
        }
        XCTAssertThrowsError(try GeminiResponseValidator.validateFoodParse(data(#"{"items": []}"#))) {
            XCTAssertEqual($0 as? GeminiValidationError, .emptyResult)
        }
    }

    func testServiceErrorIsSurfaced() {
        XCTAssertThrowsError(try GeminiResponseValidator.validateFoodParse(data(
            #"{"success": false, "error": {"code": "rate_limited", "message": "Too many requests"}}"#
        ))) {
            XCTAssertEqual($0 as? GeminiValidationError, .serviceError(code: "rate_limited", message: "Too many requests"))
        }
    }

    func testExerciseAlternativesAreRestrictedToKnownExercises() throws {
        let result = try GeminiResponseValidator.validateExerciseAlternatives(data("""
        {"success": true, "result": {"alternatives": [
          {"exercise": "Invented Super Press", "reason": "n/a", "confidence": 0.99},
          {"exercise": "incline dumbbell press", "reason": "similar pressing", "confidence": 0.7},
          {"exercise": "Dumbbell Bench Press", "reason": "similar chest pressing movement", "confidence": 0.86}
        ]}}
        """), allowedNames: ["Dumbbell Bench Press", "Incline Dumbbell Press", "Bench Press"])
        XCTAssertEqual(result.map(\.exercise), ["Dumbbell Bench Press", "Incline Dumbbell Press"])
    }

    func testExerciseAlternativesRejectInvalidConfidence() {
        XCTAssertThrowsError(try GeminiResponseValidator.validateExerciseAlternatives(data(
            #"{"alternatives": [{"exercise": "Bench Press", "reason": "x", "confidence": 3}]}"#
        ), allowedNames: ["Bench Press"]))
    }
}
