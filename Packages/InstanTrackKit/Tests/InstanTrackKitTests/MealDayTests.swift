import XCTest
@testable import InstanTrackKit

final class MealDayTests: XCTestCase {
    private let calendar: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Europe/Berlin")!
        return c
    }()
    private let day = LocalDay(year: 2026, month: 12, day: 8)
    private func at(_ hour: Int, _ minute: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 12, day: 8, hour: hour, minute: minute))!
    }

    func testUntilFourInTheMorningItIsStillYesterday() {
        let yesterday = day.adding(days: -1, calendar: calendar)
        XCTAssertEqual(LocalDay.running(at: at(1), calendar: calendar), yesterday)
        XCTAssertEqual(LocalDay.running(at: at(4), calendar: calendar), day)
        XCTAssertTrue(yesterday.isLive(at: at(3, 59), calendar: calendar))
        XCTAssertTrue(day.isLive(at: at(1), calendar: calendar))
        XCTAssertFalse(yesterday.isLive(at: at(9), calendar: calendar))
        XCTAssertFalse(day.adding(days: 1, calendar: calendar).isLive(at: at(9), calendar: calendar))
    }

    func testAMealBelongsToItsDay() throws {
        let yesterday = day.adding(days: -1, calendar: calendar)
        let now = Meal(date: at(9), slot: .morning, items: [])
        XCTAssertEqual(now.day(calendar: calendar), day)
        XCTAssertFalse(now.isAddedLater(calendar: calendar))
        let later = Meal(date: at(9), forDay: yesterday, slot: .evening, items: [])
        XCTAssertEqual(later.day(calendar: calendar), yesterday)
        XCTAssertTrue(later.isAddedLater(calendar: calendar))
        XCTAssertFalse(Meal(date: at(1), forDay: yesterday, slot: .evening, items: []).isAddedLater(calendar: calendar))
        // Entries saved before `forDay` existed.
        let old = #"{"id":"\#(UUID())","date":0,"slot":"midday","items":[],"sentTo":[]}"#
        XCTAssertNil(try JSONDecoder().decode(Meal.self, from: Data(old.utf8)).forDay)
    }

    func testDaysAreReadBackFromText() {
        XCTAssertEqual(LocalDay(day.description), day)
        XCTAssertNil(LocalDay("2026-12"))
        XCTAssertNil(LocalDay("2026-13-01"))
        XCTAssertNil(LocalDay("quatsch"))
    }

    func testNoReminderForAMealThatIsAlreadyIn() {
        let plan = ReminderPlan.upcoming(now: at(8), trackedToday: [.morning], calendar: calendar)
        XCTAssertEqual(plan.count, ReminderPlan.days * 3 - 1)
        XCTAssertLessThanOrEqual(plan.count, 64)
        XCTAssertEqual(plan.first?.slot, .midday)
        XCTAssertEqual(plan.first?.day, day)
        XCTAssertTrue(plan.contains { $0.slot == .morning && $0.day == day.adding(days: 1, calendar: calendar) })
        XCTAssertEqual(Set(plan.map(\.id)).count, plan.count)
        // Nothing for a time that is over.
        XCTAssertEqual(ReminderPlan.upcoming(now: at(14), trackedToday: [], calendar: calendar).first?.slot, .evening)
    }
}
