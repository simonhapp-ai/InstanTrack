import XCTest
import UIKit
import InstanTrackKit
@testable import InstanTrack

@MainActor
final class GroupChatTests: XCTestCase {
    private let mia = UUID()

    private func signedInModel() async throws -> (AppModel, FakeBackend) {
        let backend = FakeBackend()
        let model = AppModel(store: LocalStore(fileName: "test-\(UUID().uuidString).json"), data: AppData(), backend: backend)
        try await model.signInWithGoogle()
        try await model.addFriend(code: "LEAA2345")
        return (model, backend)
    }

    /// Lea (friend) and Mia (only known through the group).
    private func modelInGroup() async throws -> (AppModel, FakeBackend, UUID) {
        let (model, backend) = try await signedInModel()
        let id = UUID()
        backend.groupList = [RemoteGroup(id: id, name: "Crew", ownerID: backend.lea, createdAt: Date(), members: [
            .init(id: backend.lea, displayName: "Lea"), .init(id: backend.me, displayName: "Mo"), .init(id: mia, displayName: "Mia")])]
        await model.syncSocial()
        return (model, backend, id)
    }

    private func groupRow(_ group: UUID, from sender: UUID, to me: UUID, kind: String = "text", body: WireMessage.Body, shared: UUID = UUID(),
                          photo: String? = nil) -> WireMessage {
        WireMessage(id: UUID(), senderID: sender, recipientID: me, kind: kind, body: body, photoPath: photo, sentAt: Date(), groupID: group, messageID: shared)
    }

    func testCreatingAGroupAndLeavingIt() async throws {
        let (model, backend) = try await signedInModel()
        let id = try await model.createGroup(name: "  Meal-Prep ", with: [backend.lea])
        XCTAssertEqual(model.group(id)?.name, "Meal-Prep")
        XCTAssertEqual(model.group(id)?.members.map(\.id), [backend.lea])
        await model.syncSocial()
        XCTAssertEqual(model.groups.count, 1, "the server knows the same group")
        XCTAssertTrue(model.isOwner(of: model.groups[0]))
        model.sendText("Moin", to: id)
        try await model.leave(group: id)
        XCTAssertTrue(model.groups.isEmpty)
        XCTAssertTrue(model.messages(with: id).isEmpty)
    }

    func testAGroupCheckInIsSentOnceAndCountsForTheFlameOfFriendsInIt() async throws {
        let (model, backend, group) = try await modelInGroup()
        XCTAssertEqual(model.group(group)?.members.map(\.name).sorted(), ["Lea", "Mia"], "without me")
        model.addToDraft(DemoData.breakfast.compactMap { DemoData.item($0.0, $0.1) })
        model.sendDraft(to: [group])
        await model.flushOutbox()
        let sent = backend.sent.filter { $0.kind == "check_in" }
        XCTAssertEqual(sent.count, 1, "one upload, the server distributes")
        XCTAssertEqual(sent.first?.groupID, group)
        XCTAssertEqual(sent.first?.body.items?.count, 4)
        XCTAssertEqual(model.myDays(for: backend.lea)[model.today]?.sentSlots.count, 1)
        XCTAssertEqual(model.groupDay(group, person: nil).sentSlots.count, 1)
        XCTAssertNil(model.data.sentSlots[mia], "no flame with someone who is not a friend")
        XCTAssertEqual(model.data.meals.last?.sentTo, [group], "preselected next time")
    }

    func testMessagesFromGroupMembersArriveInTheGroupAlsoWithoutBeingFriends() async throws {
        let (model, backend, group) = try await modelInGroup()
        let shared = UUID()
        let body = WireMessage.Body(slot: .morning, title: "Skyr", emojis: "🥣", kcal: 320, protein: 30, dayProgress: 0.2)
        backend.queue = [groupRow(group, from: mia, to: backend.me, kind: "check_in", body: body, shared: shared),
                         groupRow(group, from: mia, to: backend.me, kind: "check_in", body: body, shared: shared),
                         groupRow(group, from: backend.lea, to: backend.me, kind: "check_in", body: body),
                         groupRow(UUID(), from: mia, to: backend.me, body: .init(text: "fremde Gruppe"))]
        await model.syncSocial()
        let messages = model.messages(with: group)
        XCTAssertEqual(messages.count, 2, "twice delivered is shown once, unknown groups are dropped")
        XCTAssertEqual(messages.first { $0.id == shared }.flatMap(model.sender)?.name, "Mia")
        XCTAssertTrue(messages.allSatisfy(\.isUnopened))
        XCTAssertTrue(backend.queue.isEmpty)
        XCTAssertEqual(model.groupDay(group, person: mia).sentSlots, [.morning])
        XCTAssertEqual(model.friendDays(for: backend.lea)[model.today]?.sentSlots, [.morning], "counts for the flame with Lea")
        XCTAssertNil(model.data.friendDays[mia])
        XCTAssertTrue(model.messages(with: backend.lea).isEmpty, "not in the chat of two")
    }

    func testMessagesWaitWhileTheGroupsCannotBeLoaded() async throws {
        let (model, backend) = try await signedInModel()
        backend.failGroups = true
        backend.queue = [groupRow(UUID(), from: backend.lea, to: backend.me, body: .init(text: "Hi"))]
        await model.syncSocial()
        XCTAssertEqual(backend.queue.count, 1)
        XCTAssertTrue(backend.acknowledged.isEmpty)
    }

    func testReactingSendsTheLastChoiceAndTakesItBack() async throws {
        let (model, backend, group) = try await modelInGroup()
        let shared = UUID()
        backend.queue = [groupRow(group, from: mia, to: backend.me, body: .init(text: "Moin"), shared: shared)]
        await model.syncSocial()
        backend.failSends = true
        model.react(to: shared, with: "❤️")
        model.react(to: shared, with: "🔥")
        XCTAssertEqual(model.messages(with: group).first?.myReaction, "🔥")
        XCTAssertEqual(model.data.outbox.count, 1)
        backend.failSends = false
        await model.flushOutbox()
        XCTAssertEqual(backend.sent.last?.reaction, .init(target: shared, emoji: "🔥", author: mia, slot: nil))
        XCTAssertEqual(backend.sent.last?.groupID, group)
        model.react(to: shared, with: "🔥")
        await model.flushOutbox()
        XCTAssertNil(model.messages(with: group).first?.myReaction)
        XCTAssertNil(backend.sent.last?.reaction?.emoji)
        // Only other people's messages.
        model.sendText("selbst", to: group)
        let mine = try XCTUnwrap(model.messages(with: group).last { $0.fromMe })
        model.react(to: mine.id, with: "❤️")
        XCTAssertTrue(model.messages(with: group).last { $0.fromMe }?.reactions.isEmpty == true)
    }

    func testReceivedReactionsAttachToTheMessageOrBecomeALineWhenItIsGone() async throws {
        let (model, backend) = try await signedInModel()
        model.sendText("Schau mal", to: backend.lea)
        let mine = try XCTUnwrap(model.messages(with: backend.lea).first)
        func reaction(_ emoji: String?) -> WireMessage {
            WireMessage(id: UUID(), senderID: backend.lea, recipientID: backend.me, kind: "reaction",
                        body: .init(slot: .midday, target: mine.id, emoji: emoji, author: backend.me), photoPath: nil, sentAt: Date())
        }
        backend.queue = [reaction("❤️")]
        await model.syncSocial()
        XCTAssertEqual(model.messages(with: backend.lea).first?.reactions, [MessageReaction(personID: backend.lea, emoji: "❤️")])
        XCTAssertEqual(model.messages(with: backend.lea).count, 1)

        // Seen and closed: the message is gone, the next reaction still reaches me – once.
        model.markChatSeen(with: backend.lea)
        model.closeChat(with: backend.lea)
        backend.queue = [reaction("🔥"), reaction(nil), reaction("Hallo")]
        await model.syncSocial()
        XCTAssertEqual(model.messages(with: backend.lea).map(\.kind), [.reacted(emoji: "🔥", slot: .midday)])
        XCTAssertEqual(model.news(with: backend.lea).total, 1)
        model.markChatSeen(with: backend.lea)
        model.closeChat(with: backend.lea)
        XCTAssertTrue(model.messages(with: backend.lea).isEmpty)
        XCTAssertTrue(backend.queue.isEmpty)
    }

    func testARejectedMessageNeverBlocksTheOthers() async throws {
        let (model, backend) = try await signedInModel()
        backend.failSends = true
        model.sendText("eins", to: backend.lea)
        model.sendText("zwei", to: backend.lea)
        await model.flushOutbox()
        backend.failSends = false
        backend.rejectOnce = true
        await model.flushOutbox()
        XCTAssertTrue(model.data.outbox.isEmpty)
        XCTAssertEqual(backend.sent.map(\.body.text), ["zwei"])
    }

    func testRemovedFromTheGroupOrSignedOutLeavesNothingBehind() async throws {
        let (model, backend, group) = try await modelInGroup()
        backend.queue = [groupRow(group, from: mia, to: backend.me, body: .init(text: "Moin"))]
        await model.syncSocial()
        backend.groupList = []
        await model.syncSocial()
        XCTAssertNil(model.group(group))
        XCTAssertTrue(model.data.messages.isEmpty)
        XCTAssertNil(model.data.groupDays[group])

        let (other, _, _) = try await modelInGroup()
        await other.signOut()
        XCTAssertTrue(other.groups.isEmpty)
    }

    func testBlockingAGroupMemberHidesTheirMessages() async throws {
        let (model, backend, group) = try await modelInGroup()
        backend.queue = [groupRow(group, from: mia, to: backend.me, body: .init(text: "Spam")),
                         groupRow(group, from: backend.lea, to: backend.me, body: .init(text: "Moin"))]
        await model.syncSocial()
        try await model.block(mia)
        XCTAssertEqual(backend.blocked, [mia])
        XCTAssertEqual(model.messages(with: group).map(\.senderID), [backend.lea])
        let url = try XCTUnwrap(model.reportURL(for: model.person(mia, in: model.group(group)), in: model.group(group)))
        XCTAssertTrue(url.absoluteString.contains(group.uuidString))
    }

    func testDemoGroupsStayOnThisPhone() async throws {
        let backend = FakeBackend()
        let model = AppModel(store: LocalStore(fileName: "test-\(UUID().uuidString).json"), data: AppData(), backend: backend)
        model.addDemoFriends()
        XCTAssertEqual(model.groups.count, 1)
        let id = try await model.createGroup(name: "Test", with: Set(model.friends.prefix(2).map(\.id)))
        model.sendText("hi", to: id)
        XCTAssertTrue(model.data.outbox.isEmpty)
        XCTAssertTrue(backend.groupList.isEmpty)
        model.removeDemoFriends()
        XCTAssertTrue(model.groups.isEmpty)
        XCTAssertTrue(model.data.messages.isEmpty)
    }
}
