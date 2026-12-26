import XCTest
@testable import InstanTrackKit

final class NutritionTests: XCTestCase {
    func testScalingAndSumKeepUnknownsNil() {
        let a = Nutrients(kcal: 100, protein: 10, carbs: nil, fat: 2, micros: [.iron: 1])
        let b = Nutrients(kcal: 50, protein: nil, carbs: nil, fat: 1, micros: [.iron: 2, .calcium: 100])
        let sum = a.scaled(by: 2) + b
        XCTAssertEqual(sum.kcal, 250)
        XCTAssertEqual(sum.protein, 20)
        XCTAssertNil(sum.carbs)
        XCTAssertEqual(sum.micros[.iron], 4)
        XCTAssertEqual(sum.micros[.calcium], 100)
    }

    func testMicroRankingOrdersByShareOfReference() {
        // 40 mg vitamin C = 50 %, 400 mg calcium = 50 %, 7 mg iron = 50 %, 1 µg D = 20 %
        let n = Nutrients(micros: [.vitaminC: 40, .vitaminD: 1, .iron: 10.5, .potassium: 100])
        let top = MicroRanking.top(n, count: 2)
        XCTAssertEqual(top.map(\.nutrient), [.iron, .vitaminC])
        XCTAssertEqual(MicroRanking.all(n).count, 4)
    }

    func testLibraryLoadsAndHasCoreValues() {
        XCTAssertGreaterThan(FoodLibrary.foods.count, 70)
        for food in FoodLibrary.foods {
            XCTAssertTrue(food.per100.hasCoreValues, food.name)
            XCTAssertFalse(food.portions.isEmpty, food.name)
            // Energy roughly matches macros (Atwater; alcohol has 7 kcal/g and is not a macro here).
            if ["lib:bier", "lib:wein", "lib:sekt", "lib:weizenbier", "lib:radler"].contains(food.id) { continue }
            let atwater = (food.per100.protein! + food.per100.carbs!) * 4 + food.per100.fat! * 9
            XCTAssertLessThan(abs(atwater - food.per100.kcal!), max(25, food.per100.kcal! * 0.2), food.name)
        }
    }

    func testLibrarySearch() {
        XCTAssertEqual(FoodLibrary.search("bana").first?.name, "Banane")
        XCTAssertEqual(FoodLibrary.bestMatch("haferflocken")?.id, "lib:haferflocken")
        XCTAssertEqual(FoodLibrary.bestMatch("Äpfel")?.id, "lib:apfel")
        XCTAssertEqual(FoodLibrary.bestMatch("eier")?.id, "lib:ei")
        XCTAssertNil(FoodLibrary.bestMatch("xylophon"))
        XCTAssertEqual(FoodLibrary.bestMatch("Nudeln mit Linsen-Bolo")?.id, "lib:nudeln", "\"mit\" names no food")
        XCTAssertEqual(FoodLibrary.exactMatch("Kaffee")?.id, "lib:kaffee")
        XCTAssertEqual(FoodLibrary.exactMatch("Bananen")?.id, "lib:banane")
        XCTAssertNil(FoodLibrary.exactMatch("Lachs-Nigiri"))
        XCTAssertNil(FoodLibrary.exactMatch("Nudeln mit Linsen-Bolo"))
        // Similar foods help the search but are not the same thing.
        XCTAssertEqual(FoodLibrary.exactMatch("Feta")?.id, "lib:feta")
        XCTAssertEqual(FoodLibrary.exactMatch("Möhren")?.id, "lib:karotte")
        XCTAssertEqual(FoodLibrary.exactMatch("Reis")?.id, "lib:reis")
        XCTAssertEqual(FoodLibrary.exactMatch("Brot")?.id, "lib:vollkornbrot")
        XCTAssertEqual(FoodLibrary.exactMatch("Hähnchen")?.id, "lib:haehnchen")
        XCTAssertEqual(FoodLibrary.exactMatch("Hähnchen paniert")?.id, "lib:backhaehnchen")
        XCTAssertEqual(FoodLibrary.exactMatch("Kirschtomate")?.id, "lib:tomate")
        XCTAssertEqual(FoodLibrary.bestMatch("Wasser")?.id, "lib:wasser", "not a watermelon")
        XCTAssertEqual(FoodLibrary.bestMatch("Bergkäse")?.id, "lib:gouda")
        for name in ["Bergkäse", "Bulgur", "Honigbrot"] { XCTAssertNil(FoodLibrary.exactMatch(name), name) }
    }

    func testBarcodeValidator() {
        XCTAssertTrue(BarcodeValidator.isValidGTIN("4006381333931"))
        XCTAssertFalse(BarcodeValidator.isValidGTIN("4006381333932"))
        XCTAssertFalse(BarcodeValidator.isValidGTIN("abc"))
    }
}

final class FoodTextParserTests: XCTestCase {
    func testMealSentence() {
        let parsed = FoodTextParser.parse("Ich hatte 200 g Haferflocken mit einer Banane und einem Glas Milch")
        XCTAssertEqual(parsed.count, 3)
        XCTAssertEqual(parsed[0].food?.id, "lib:haferflocken")
        XCTAssertEqual(parsed[0].amount, 200)
        XCTAssertFalse(parsed[0].amountIsEstimate)
        XCTAssertEqual(parsed[1].food?.id, "lib:banane")
        XCTAssertEqual(parsed[1].amount, 120)
        XCTAssertEqual(parsed[2].food?.id, "lib:milch")
        XCTAssertEqual(parsed[2].amount, 200)
    }

    func testNumberWordsAndPortions() {
        let parsed = FoodTextParser.parse("zwei Scheiben Vollkornbrot, drei Eier und 1,5 Liter Cola Zero")
        XCTAssertEqual(parsed.map(\.food?.id), ["lib:vollkornbrot", "lib:ei", "lib:colazero"])
        XCTAssertEqual(parsed.map(\.amount), [100, 180, 1500])
    }

    func testCompactWeight() {
        let parsed = FoodTextParser.parse("150g Skyr")
        XCTAssertEqual(parsed.first?.food?.id, "lib:skyr")
        XCTAssertEqual(parsed.first?.amount, 150)
    }

    func testUnknownStaysUnmatched() {
        let parsed = FoodTextParser.parse("ein Stück Zitronentarte")
        XCTAssertEqual(parsed.count, 1)
        XCTAssertNil(parsed[0].food)
        XCTAssertEqual(parsed[0].query, "zitronentarte")
    }
}

final class GoalTests: XCTestCase {
    func testMifflinGoals() {
        let p = BodyProfile(sex: .male, age: 30, heightCm: 180, weightKg: 80, everyday: .physical, goal: .maintain)
        // BMR = 800 + 1125 - 150 + 5 = 1780; × 1.4 = 2492 → 2490
        let g = GoalCalculator.goals(for: p)
        XCTAssertEqual(g.kcal, 2490)
        XCTAssertEqual(g.protein, 144)
        XCTAssertEqual(g.fat, 83)
        XCTAssertEqual(g.waterMl, 2750)
    }

    func testLosingNeverBelowFloor() {
        let p = BodyProfile(sex: .female, age: 60, heightCm: 150, weightKg: 45, everyday: .sitting, goal: .lose)
        XCTAssertEqual(GoalCalculator.goals(for: p).kcal, 1200)
    }

    func testGoalRule() {
        let goals = DailyGoals(kcal: 2000, protein: 100, carbs: 200, fat: 70, waterMl: 2000)
        XCTAssertTrue(GoalRule.standard.isMet(Nutrients(kcal: 1900, protein: 90), goals: goals))
        XCTAssertFalse(GoalRule.standard.isMet(Nutrients(kcal: 2400, protein: 120), goals: goals))
        XCTAssertFalse(GoalRule.standard.isMet(Nutrients(kcal: 2000, protein: 50), goals: goals))
        XCTAssertFalse(GoalRule.standard.isMet(Nutrients(), goals: goals))
    }
}

final class StreakTests: XCTestCase {
    var calendar: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Europe/Berlin")!
        return c
    }()

    // Monday 7 Dec 2026
    let monday = LocalDay(year: 2026, month: 12, day: 7)

    func testDiaryStreakTodayOpenDoesNotBreak() {
        let days: Set<LocalDay> = [monday.adding(days: -1, calendar: calendar), monday.adding(days: -2, calendar: calendar)]
        XCTAssertEqual(DiaryStreak.current(loggedDays: days, today: monday, calendar: calendar), 2)
        XCTAssertEqual(DiaryStreak.current(loggedDays: days.union([monday]), today: monday, calendar: calendar), 3)
        XCTAssertEqual(DiaryStreak.longest(loggedDays: days, calendar: calendar), 2)
    }

    private let done = PersonDay(sentSlots: Set(DaySlot.allCases))

    func testFlameGrowsOnlyWhenBothDeliver() {
        let start = monday
        var me: [LocalDay: PersonDay] = [:], friend: [LocalDay: PersonDay] = [:]
        for i in 0..<3 { me[start.adding(days: i, calendar: calendar)] = done; friend[start.adding(days: i, calendar: calendar)] = done }
        let state = FlameEngine.evaluate(start: start, today: start.adding(days: 3, calendar: calendar), me: me, friend: friend, calendar: calendar)
        XCTAssertEqual(state.count, 3)
        XCTAssertTrue(state.atRisk)
        XCTAssertEqual(state.freezesLeftMe, 1)
    }

    func testThreeMealsAreEnoughAndAMissingOneIsNot() throws {
        XCTAssertTrue(done.delivered(required: FlameEngine.defaultRequired))
        XCTAssertFalse(PersonDay(sentSlots: [.morning, .midday]).delivered(required: FlameEngine.defaultRequired))
        // Saved by a version that still asked for the goal.
        let old = try JSONDecoder().decode(PersonDay.self, from: Data(#"{"sentSlots":["morning","midday","evening"],"goalMet":false}"#.utf8))
        XCTAssertTrue(old.delivered(required: FlameEngine.defaultRequired))
    }

    func testEachPersonHasOwnFreezePerWeek() {
        let d = (0..<6).map { monday.adding(days: $0, calendar: calendar) }
        var me: [LocalDay: PersonDay] = [:], friend: [LocalDay: PersonDay] = [:]
        for day in d { me[day] = done; friend[day] = done }
        me[d[2]] = PersonDay()       // I miss Wednesday → my freeze
        friend[d[3]] = PersonDay()   // friend misses Thursday → their freeze
        let state = FlameEngine.evaluate(start: d[0], today: d[5], me: me, friend: friend, calendar: calendar)
        XCTAssertEqual(state.count, 4) // Mon, Tue, Fri grew + Sat (today) complete
        XCTAssertEqual(state.freezesLeftMe, 0)
        XCTAssertEqual(state.freezesLeftFriend, 0)
        XCTAssertEqual(state.history[2].outcome, .frozen([.me]))
    }

    func testSecondMissInSameWeekBreaks() {
        let d = (0..<5).map { monday.adding(days: $0, calendar: calendar) }
        var me: [LocalDay: PersonDay] = [:], friend: [LocalDay: PersonDay] = [:]
        for day in d { me[day] = done; friend[day] = done }
        me[d[1]] = PersonDay()
        me[d[3]] = PersonDay()
        let state = FlameEngine.evaluate(start: d[0], today: d[4], me: me, friend: friend, calendar: calendar)
        XCTAssertEqual(state.history[3].outcome, .broken)
        XCTAssertEqual(state.count, 1) // only today after the break
    }

    func testFreezeRenewsNextWeek() {
        let d = (0..<10).map { monday.adding(days: $0, calendar: calendar) }
        var me: [LocalDay: PersonDay] = [:], friend: [LocalDay: PersonDay] = [:]
        for day in d { me[day] = done; friend[day] = done }
        me[d[2]] = PersonDay()   // this week
        me[d[8]] = PersonDay()   // next week (Tuesday)
        let state = FlameEngine.evaluate(start: d[0], today: d[9], me: me, friend: friend, calendar: calendar)
        XCTAssertEqual(state.count, 8)
    }

    func testDaySlots() {
        func at(_ hour: Int) -> Date { calendar.date(from: DateComponents(year: 2026, month: 12, day: 8, hour: hour))! }
        XCTAssertEqual(DaySlot(date: at(8), calendar: calendar), .morning)
        XCTAssertEqual(DaySlot(date: at(13), calendar: calendar), .midday)
        XCTAssertEqual(DaySlot(date: at(20), calendar: calendar), .evening)
        XCTAssertEqual(DaySlot(date: at(1), calendar: calendar), .evening)
    }

    func testTodaysProgressIsOnlyFullWhenTheDayCounts() {
        let all = PersonDay(sentSlots: Set(DaySlot.allCases))
        func state(_ mine: PersonDay, _ friend: PersonDay, done: Bool) -> FlameState {
            FlameState(count: 3, todayComplete: done, todayMine: mine, todayFriend: friend, freezesLeftMe: 1, freezesLeftFriend: 1, history: [])
        }
        XCTAssertEqual(state(PersonDay(), PersonDay(), done: false).progressToday, 0)
        XCTAssertEqual(state(PersonDay(sentSlots: [.morning]), PersonDay(sentSlots: [.morning]), done: false).progressToday, 1.0 / 3, accuracy: 0.001)
        XCTAssertEqual(state(all, PersonDay(sentSlots: [.midday]), done: false).stepsToday, 4)
        XCTAssertLessThan(state(all, all, done: false).progressToday, 1)
        XCTAssertEqual(state(all, all, done: true).progressToday, 1)
    }
}
