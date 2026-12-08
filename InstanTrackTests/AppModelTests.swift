import XCTest
import InstanTrackKit
@testable import InstanTrack

@MainActor
final class AppModelTests: XCTestCase {
    private func makeModel(hour: Int) -> AppModel {
        let model = AppModel(store: LocalStore(fileName: "test-\(UUID().uuidString).json"), data: AppData())
        let date = Calendar.current.date(from: DateComponents(year: 2026, month: 12, day: 8, hour: hour, minute: 5))!
        model.now = { date }
        return model
    }

    func testSendDraftLogsMealAndChecksInWithFriends() throws {
        let model = makeModel(hour: 8)
        model.addDemoFriends()
        let lea = try XCTUnwrap(model.friends.first)
        model.addToDraft(DemoData.breakfast.compactMap { DemoData.item($0.0, $0.1) })
        XCTAssertEqual(model.draft.count, 4)

        model.sendDraft(to: [lea.id])

        XCTAssertTrue(model.draft.isEmpty)
        XCTAssertEqual(model.meals(on: model.today).count, 1)
        XCTAssertEqual(model.meals(on: model.today).first?.slot, .morning)
        XCTAssertEqual(model.myDays(for: lea.id)[model.today]?.sentSlots, [.morning])
        XCTAssertEqual(model.diaryStreak, 1)
        XCTAssertEqual(model.recentFoods.first?.id, "lib:whey")
    }

    func testFlameNeedsMyCheckInsNotOnlyTheFriends() throws {
        let model = makeModel(hour: 20)
        model.addDemoFriends()
        let friend = try XCTUnwrap(model.friends.first)
        XCTAssertEqual(model.flame(for: friend).count, 0)
        XCTAssertFalse(model.flame(for: friend).todayComplete)
    }

    func testWaterNeverNegative() {
        let model = makeModel(hour: 12)
        model.addWater(250, on: model.today)
        model.addWater(-500, on: model.today)
        XCTAssertEqual(model.water(on: model.today), 0)
    }

    func testOnDeviceParserResolvesSpokenMeal() {
        let parsed = FoodTextParser.parse("zwei Scheiben Vollkornbrot mit Frischkäse, ein Ei und einen Cappuccino")
        let items = FoodResolver.resolve(parsed, origin: .voice)
        XCTAssertEqual(items.map(\.food.id), ["lib:vollkornbrot", "lib:frischkaese", "lib:ei", "lib:cappuccino"])
        XCTAssertEqual(items.first?.amount, 100)
    }
}
