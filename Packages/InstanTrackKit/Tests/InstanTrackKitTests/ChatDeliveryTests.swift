import XCTest
@testable import InstanTrackKit

final class ChatDeliveryTests: XCTestCase {
    let me = UUID(uuidString: "0A000000-0000-4000-8000-0000000000A1")!
    let friend = UUID(uuidString: "0B000000-0000-4000-8000-0000000000B1")!
    let other = UUID()
    let date = Date(timeIntervalSince1970: 1_780_000_000)

    var snapshot: CheckInSnapshot {
        CheckInSnapshot(slot: .midday, title: "Bowl mit Hähnchen", emojis: "🥗", kcal: 640, protein: 41, carbs: 70, fat: 20,
                        dayProgress: 0.55, photoFile: "meal.jpg")
    }

    func testCheckInRoundTripKeepsNumbersAndPhotoPathIsLowercase() throws {
        let sent = ChatMessage(friendID: friend, fromMe: true, date: date, kind: .checkIn(snapshot))
        let wire = try XCTUnwrap(WireMessage(outgoing: sent, from: me))
        XCTAssertEqual(wire.kind, "check_in")
        XCTAssertEqual(wire.recipientID, friend)
        XCTAssertEqual(wire.photoPath, "\(me.uuidString.lowercased())/\(sent.id.uuidString.lowercased()).jpg")

        // JSON uses the column names.
        let json = String(decoding: try JSONEncoder().encode(wire), as: UTF8.self)
        for key in ["sender_id", "recipient_id", "photo_path", "sent_at", "day_progress"] { XCTAssertTrue(json.contains(key), key) }

        let received = try XCTUnwrap(wire.incoming(photoFile: "downloaded.jpg"))
        XCTAssertEqual(received.id, sent.id)
        XCTAssertEqual(received.friendID, me, "the sender is the friend on the other phone")
        XCTAssertFalse(received.fromMe)
        XCTAssertTrue(received.isUnopened)
        guard case .checkIn(let got) = received.kind else { return XCTFail() }
        XCTAssertEqual(got.kcal, 640)
        XCTAssertEqual(got.slot, .midday)
        XCTAssertEqual(got.photoFile, "downloaded.jpg")
    }

    func testTextIsTrimmedAndEmptyOrUnknownIsDropped() {
        XCTAssertNil(WireMessage(outgoing: ChatMessage(friendID: friend, fromMe: true, date: date, kind: .text("  ")), from: me))
        XCTAssertNil(WireMessage(outgoing: ChatMessage(friendID: friend, fromMe: false, date: date, kind: .text("hi")), from: me))
        let long = WireMessage(outgoing: ChatMessage(friendID: friend, fromMe: true, date: date, kind: .text(String(repeating: "a", count: 3000))), from: me)
        XCTAssertEqual(long?.body.text?.count, WireMessage.maxTextLength)
        XCTAssertNil(long?.photoPath)
        let future = WireMessage(id: UUID(), senderID: friend, recipientID: me, kind: "video", body: .init(), photoPath: nil, sentAt: date)
        XCTAssertNil(future.incoming(photoFile: nil))
    }

    func testOldSavedDataDecodesWithoutTheNewFields() throws {
        let old = #"{"id":"\#(UUID())","friendID":"\#(friend)","fromMe":false,"date":0,"kind":{"goalReached":{}}}"#
        let message = try JSONDecoder().decode(ChatMessage.self, from: Data(old.utf8))
        XCTAssertFalse(message.saved)
        XCTAssertNil(message.openedAt)
    }

    func testSeenMessagesVanishWhenTheChatClosesUnlessSaved() {
        let unopened = ChatMessage(friendID: friend, fromMe: false, date: date, kind: .text("neu"))
        let opened = ChatMessage(friendID: friend, fromMe: false, date: date, kind: .checkIn(snapshot), openedAt: date)
        let saved = ChatMessage(friendID: friend, fromMe: false, date: date, kind: .text("merken"), openedAt: date, saved: true)
        let mineSeen = ChatMessage(friendID: friend, fromMe: true, date: date, kind: .text("hi"), openedAt: date)
        let elsewhere = ChatMessage(friendID: other, fromMe: false, date: date, kind: .text("x"), openedAt: date)
        let all = [unopened, opened, saved, mineSeen, elsewhere]

        let after = ChatRetention.afterClosing(all, friendID: friend)
        XCTAssertEqual(after.map(\.id), [unopened.id, saved.id, elsewhere.id])
        // After a restart every chat is closed.
        XCTAssertEqual(ChatRetention.afterClosing(all, friendID: nil).map(\.id), [unopened.id, saved.id])
    }

    func testFlameLogRecordsMealsOnly() {
        var days: [String: PersonDay] = [:]
        for kind: ChatMessage.Kind in [.checkIn(snapshot), .text("hi"), .goalReached] {
            FlameLog.record(ChatMessage(friendID: friend, fromMe: false, date: date, kind: kind), in: &days)
        }
        XCTAssertEqual(days, [LocalDay(date).description: PersonDay(sentSlots: [.midday])])
    }

    func testALateDinnerCountsForTheEveningBeforeAndNothingOlder() throws {
        let sent = LocalDay(date)
        func record(_ day: LocalDay?) throws -> [String: PersonDay] {
            var late = snapshot
            (late.slot, late.day) = (.evening, day)
            // Over the wire, as the friend's phone gets it.
            let wire = try XCTUnwrap(WireMessage(outgoing: ChatMessage(friendID: friend, fromMe: true, date: date, kind: .checkIn(late)), from: me))
            let copy = try JSONDecoder().decode(WireMessage.self, from: JSONEncoder().encode(wire))
            var days: [String: PersonDay] = [:]
            FlameLog.record(try XCTUnwrap(copy.incoming(photoFile: nil)), in: &days)
            return days
        }
        XCTAssertEqual(try record(sent.adding(days: -1)), [sent.adding(days: -1).description: PersonDay(sentSlots: [.evening])])
        XCTAssertEqual(try record(sent.adding(days: -5)), [sent.description: PersonDay(sentSlots: [.evening])])
        XCTAssertEqual(try record(nil), [sent.description: PersonDay(sentSlots: [.evening])])
    }
}
