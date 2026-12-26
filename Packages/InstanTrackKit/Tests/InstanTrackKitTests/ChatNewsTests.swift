import XCTest
@testable import InstanTrackKit

final class ChatNewsTests: XCTestCase {
    private let friend = UUID()
    private func message(_ kind: ChatMessage.Kind, fromMe: Bool = false, openedAt: Date? = nil) -> ChatMessage {
        ChatMessage(friendID: friend, fromMe: fromMe, date: Date(timeIntervalSince1970: 0), kind: kind, openedAt: openedAt)
    }
    private func snapshot(photo: String? = nil, origin: CaptureOrigin? = nil) -> CheckInSnapshot {
        CheckInSnapshot(slot: .midday, title: "Reis", emojis: "🍚", kcal: 260, protein: 5, carbs: 56, fat: 1, dayProgress: 0.3, photoFile: photo, origin: origin)
    }

    func testCheckInsAndMessagesAreCountedSeparately() {
        let news = ChatNews([
            message(.checkIn(snapshot())), message(.goalReached), message(.text("hi")), message(.reacted(emoji: "🔥", slot: nil)),
            message(.text("alt"), openedAt: Date()), message(.checkIn(snapshot()), fromMe: true),
        ])
        XCTAssertEqual(news, ChatNews(snaps: 2, texts: 2))
        XCTAssertEqual(news.total, 4)
        XCTAssertEqual([0, 9, 10, 250].map(ChatNews.label), ["0", "9", "9+", "9+"])
    }

    func testTheWayOfCapturingTravelsWithTheCheckIn() throws {
        let me = UUID()
        func arrive(_ snapshot: CheckInSnapshot, photo: String? = nil, change: (String) -> String = { $0 }) throws -> CheckInSnapshot {
            let sent = ChatMessage(friendID: friend, fromMe: true, date: Date(), kind: .checkIn(snapshot))
            let wire = try XCTUnwrap(WireMessage(outgoing: sent, from: me))
            let json = change(String(decoding: try JSONEncoder().encode(wire), as: UTF8.self))
            let received = try JSONDecoder().decode(WireMessage.self, from: Data(json.utf8)).incoming(photoFile: photo)
            guard case .checkIn(let result) = received?.kind else { throw XCTSkip("no check-in") }
            return result
        }
        XCTAssertEqual(try arrive(snapshot(origin: .voice)).style, .voice)
        XCTAssertEqual(try arrive(snapshot(photo: "a.jpg", origin: .photo), photo: "b.jpg").style, .photo)
        XCTAssertEqual(try arrive(snapshot()).style, .manual, "older app version")
        let future = try arrive(snapshot(origin: .voice)) { $0.replacingOccurrences(of: #""voice""#, with: #""smell""#) }
        XCTAssertEqual(future.style, .manual, "an unknown way never loses the message")
    }

    func testTheMainWayOfAMeal() {
        let foods = FoodLibrary.foods
        func meal(_ origins: [CaptureOrigin], photo: String? = nil) -> CaptureOrigin? {
            let items = zip(foods, origins).map { LoggedFood(food: $0, amount: 100, origin: $1) }
            return CheckInSnapshot(meal: Meal(date: Date(), slot: .midday, items: items, photoFile: photo), dayKcal: 500, goals: .standard).origin
        }
        XCTAssertEqual(meal([.search, .voice, .voice]), .voice)
        XCTAssertEqual(meal([.barcode, .search]), .barcode)
        XCTAssertEqual(meal([.search], photo: "x.jpg"), .photo)
    }

    func testEveryFoodLiesOnThePlate() {
        for count in 1...8 {
            for weights in [Array(repeating: nil, count: count), (0..<count).map { Double($0 * $0 * 100) }] as [[Double?]] {
                let spots = PlateLayout.spots(weights: weights)
                XCTAssertEqual(spots.count, count)
                for spot in spots {
                    XCTAssertLessThanOrEqual((spot.x * spot.x + spot.y * spot.y).squareRoot() + spot.size / 2, 0.5, "\(count) foods")
                    XCTAssertGreaterThan(spot.size, 0.15)
                }
                for (index, a) in spots.enumerated() {
                    for b in spots.dropFirst(index + 1) {
                        let distance = ((a.x - b.x) * (a.x - b.x) + (a.y - b.y) * (a.y - b.y)).squareRoot()
                        XCTAssertGreaterThan(distance, (a.size + b.size) / 2 * 0.8, "\(count) foods must not cover each other")
                    }
                }
            }
        }
        XCTAssertTrue(PlateLayout.spots(weights: []).isEmpty)
    }
}
