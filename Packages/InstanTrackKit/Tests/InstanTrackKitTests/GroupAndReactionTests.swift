import XCTest
@testable import InstanTrackKit

final class GroupAndReactionTests: XCTestCase {
    let me = UUID(uuidString: "0A000000-0000-4000-8000-0000000000A1")!
    let lea = UUID(uuidString: "0B000000-0000-4000-8000-0000000000B1")!
    let group = UUID()
    let date = Date(timeIntervalSince1970: 1_780_000_000)

    private func item(_ id: String, _ amount: Double, estimate: Bool = false) throws -> LoggedFood {
        LoggedFood(food: try XCTUnwrap(FoodLibrary.food(id: "lib:\(id)")), amount: amount, amountIsEstimate: estimate, origin: .search)
    }

    func testTheSnapshotListsTheFoodsAndFitsTheServerLimit() throws {
        let banana = try item("banane", 120, estimate: true)
        let meal = Meal(date: date, slot: .morning, items: [banana] + Array(repeating: try item("haferflocken", 80), count: 10))
        let snapshot = CheckInSnapshot(meal: meal, dayKcal: 500, goals: .standard)
        XCTAssertEqual(snapshot.items?.count, CheckInSnapshot.maxItems)
        XCTAssertEqual(snapshot.moreItems, 3)
        XCTAssertEqual(snapshot.items?.first?.amount, "≈ 120 g")
        XCTAssertEqual(snapshot.items?.first?.kcal, banana.nutrients.kcal)
        let wire = try XCTUnwrap(WireMessage(outgoing: ChatMessage(friendID: lea, fromMe: true, date: date, kind: .checkIn(snapshot)), from: me))
        XCTAssertLessThan(try JSONEncoder().encode(wire.body).count, 3000)
        guard case .checkIn(let got) = try XCTUnwrap(wire.incoming(photoFile: nil)).kind else { return XCTFail() }
        XCTAssertEqual(got.items, snapshot.items)
        XCTAssertEqual(got.moreItems, 3)
    }

    func testCheckInsFromOlderVersionsStillDecode() throws {
        let old = #"{"slot":"morning","title":"Skyr","emojis":"🥣","kcal":320,"dayProgress":0.2}"#
        let snapshot = try JSONDecoder().decode(CheckInSnapshot.self, from: Data(old.utf8))
        XCTAssertNil(snapshot.items)
        XCTAssertEqual(snapshot.kcal, 320)
    }

    func testAGroupMessageHasOneSharedIDAndArrivesInTheGroupChat() throws {
        let sent = ChatMessage(friendID: group, fromMe: true, date: date, kind: .text("Moin"))
        let wire = try XCTUnwrap(WireMessage(outgoing: sent, from: me, toGroup: true))
        XCTAssertEqual(wire.groupID, group)
        XCTAssertEqual(wire.messageID, sent.id)
        // The server gives every member their own row id.
        var row = wire
        row.id = UUID()
        row.recipientID = lea
        let received = try XCTUnwrap(row.incoming(photoFile: nil))
        XCTAssertEqual(received.id, sent.id)
        XCTAssertEqual(received.friendID, group, "the chat is the group")
        XCTAssertEqual(received.senderID, me)
        // A direct message never mentions the group columns.
        let direct = try XCTUnwrap(WireMessage(outgoing: ChatMessage(friendID: lea, fromMe: true, date: date, kind: .text("Hi")), from: me))
        XCTAssertFalse(String(decoding: try JSONEncoder().encode(direct), as: UTF8.self).contains("group_id"))
    }

    func testReactionsOnePerPersonChangeAndTakeBack() {
        var message = ChatMessage(friendID: group, senderID: lea, fromMe: false, date: date, kind: .text("Moin"))
        message.react(personID: nil, emoji: "❤️")
        message.react(personID: lea, emoji: "🔥")
        message.react(personID: nil, emoji: "💪")
        XCTAssertEqual(message.myReaction, "💪")
        XCTAssertEqual(message.reactions.count, 2)
        message.react(personID: nil, emoji: nil)
        message.react(personID: nil, emoji: nil)
        XCTAssertEqual(message.reactions, [MessageReaction(personID: lea, emoji: "🔥")])
    }

    func testOnlyOneRealEmojiIsAccepted() {
        for emoji in MessageReaction.choices + ["👍🏽", "👨‍👩‍👧", "🇩🇪"] { XCTAssertEqual(MessageReaction.clean(emoji), emoji) }
        for text in [nil, "", "a", "7", "❤️❤️", "Hallo", "<", " "] as [String?] { XCTAssertNil(MessageReaction.clean(text), text ?? "nil") }
    }

    func testAReactionCarriesTargetAuthorAndSlot() throws {
        let snapshot = CheckInSnapshot(slot: .evening, title: "Lachs", emojis: "🐟", kcal: 600, protein: 40, carbs: nil, fat: nil, dayProgress: 0.9)
        let message = ChatMessage(friendID: group, senderID: lea, fromMe: false, date: date, kind: .checkIn(snapshot))
        let wire = WireMessage(reaction: "🔥", to: message, from: me, inGroup: true, date: date)
        XCTAssertEqual(wire.reaction, .init(target: message.id, emoji: "🔥", author: lea, slot: .evening))
        XCTAssertEqual(wire.groupID, group)
        XCTAssertNil(wire.incoming(photoFile: nil), "older versions and the chat never show it as a message")
        let back = WireMessage(reaction: nil, to: message, from: me, inGroup: true, date: date)
        XCTAssertNotNil(back.reaction)
        XCTAssertNil(back.reaction?.emoji)
    }
}
