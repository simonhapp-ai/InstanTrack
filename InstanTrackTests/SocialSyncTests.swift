import XCTest
import UIKit
import InstanTrackKit
@testable import InstanTrack

/// In-memory stand-in for the `track` schema: a queue per recipient, photos by path.
@MainActor
final class FakeBackend: SocialBackend {
    let me = UUID()
    let lea = UUID()
    var queue: [WireMessage] = []
    var photos: [String: Data] = [:]
    var sent: [WireMessage] = []
    var acknowledged: [UUID] = []
    var friendList: [RemoteFriend] = []
    var failSends = false
    var foods: [RecognizedFood] = []
    var photoError: Error?
    var scannedPhotos: [Data] = []

    var readTexts: [String] = []

    func recognizeFood(text: String) async throws -> [RecognizedFood] {
        readTexts.append(text)
        if let photoError { throw photoError }
        return foods
    }

    func recognizeFood(jpeg: Data) async throws -> [RecognizedFood] {
        scannedPhotos.append(jpeg)
        if let photoError { throw photoError }
        return foods
    }

    var isOffline = false
    var isSignedOut = false
    func restoreSession() async throws -> (id: UUID, email: String?)? {
        if isOffline { throw URLError(.notConnectedToInternet) }
        return isSignedOut ? nil : (me, "me@example.com")
    }
    func signInWithApple(idToken: String, nonce: String, fullName: String?) async throws -> (id: UUID, email: String?, name: String?) { (me, nil, fullName) }
    func signInWithGoogle() async throws -> (id: UUID, email: String?, name: String?) { (me, "me@example.com", "Mo") }
    func signIn(email: String, password: String) async throws -> (id: UUID, email: String?) { (me, email) }
    func signUp(email: String, password: String) async throws -> (id: UUID, email: String?)? { nil }
    func handle(url: URL) async -> (id: UUID, email: String?)? { nil }
    func signOut() async {}
    func deleteAccount() async throws {}
    func ensureProfile(userID: UUID, name: String) async throws -> (name: String, code: String) { (name, "K7PX4M2Q") }
    func rename(userID: UUID, to name: String) async throws { if isOffline { throw URLError(.notConnectedToInternet) } }
    var profile = RemoteProfile(score: 0, avatarAt: nil)
    var avatars: [UUID: Data] = [:]
    var avatarLoads = 0
    func myProfile() async throws -> RemoteProfile { profile }
    func setAvatar(_ jpeg: Data?, me: UUID) async throws -> String? {
        if failSends { throw URLError(.notConnectedToInternet) }
        avatars[me] = jpeg
        profile.avatarAt = jpeg == nil ? nil : "v\(avatars.count)-\(jpeg!.count)"
        return profile.avatarAt
    }
    func avatar(of person: UUID) async throws -> Data {
        avatarLoads += 1
        guard let data = avatars[person] else { throw URLError(.fileDoesNotExist) }
        return data
    }
    func friends() async throws -> [RemoteFriend] { friendList }
    func addFriend(code: String) async throws -> RemoteFriend {
        guard code == "LEAA2345" else { throw BackendError.friendCodeNotFound }
        let friend = RemoteFriend(id: lea, displayName: "Lea", since: Date())
        friendList = [friend]
        return friend
    }
    func removeFriend(_ id: UUID, me: UUID) async throws {
        if isOffline { throw URLError(.notConnectedToInternet) }
        friendList.removeAll { $0.id == id }
    }
    var blocked: [UUID] = []
    func block(_ id: UUID) async throws {
        if isOffline { throw URLError(.notConnectedToInternet) }
        blocked.append(id)
        friendList.removeAll { $0.id == id }
    }
    var groupList: [RemoteGroup] = []
    var failGroups = false
    var rejectOnce = false
    func groups() async throws -> [RemoteGroup] {
        if failGroups { throw URLError(.notConnectedToInternet) }
        return groupList
    }
    func createGroup(id: UUID, name: String, people: [UUID]) async throws {
        groupList.append(RemoteGroup(id: id, name: name, ownerID: me, createdAt: Date(),
                                     members: ([me] + people).map { .init(id: $0, displayName: $0 == lea ? "Lea" : "Person") }))
    }
    func addToGroup(_ id: UUID, people: [UUID]) async throws {}
    func renameGroup(_ id: UUID, to name: String) async throws {}
    func leaveGroup(_ id: UUID, person: UUID?) async throws { groupList.removeAll { $0.id == id && person == nil } }
    func send(_ message: WireMessage, photo: Data?) async throws {
        if failSends { throw URLError(.notConnectedToInternet) }
        if rejectOnce { rejectOnce = false; throw BackendError.rejected }
        if let path = message.photoPath, let photo { photos[path] = photo }
        sent.append(message)
    }
    func inbox(me: UUID) async throws -> [WireMessage] { queue.filter { $0.recipientID == me } }
    func downloadPhoto(path: String) async throws -> Data {
        guard let data = photos[path] else { throw URLError(.fileDoesNotExist) }
        return data
    }
    func acknowledge(_ message: WireMessage) async throws {
        acknowledged.append(message.id)
        queue.removeAll { $0.id == message.id }
        if let path = message.photoPath { photos[path] = nil }
    }
    func cleanUpExpired(me: UUID) async throws {}
}

@MainActor
final class SocialSyncTests: XCTestCase {
    private func signedInModel() async throws -> (AppModel, FakeBackend) {
        let backend = FakeBackend()
        let model = AppModel(store: LocalStore(fileName: "test-\(UUID().uuidString).json"), data: AppData(), backend: backend)
        try await model.signInWithGoogle()
        try await model.addFriend(code: "LEAA2345")
        return (model, backend)
    }

    func testSignInCreatesTheAccountAndAFriendCodeAddsTheFriend() async throws {
        let (model, backend) = try await signedInModel()
        XCTAssertEqual(model.account?.displayName, "Mo")
        XCTAssertEqual(model.account?.friendCode, "K7PX4M2Q")
        XCTAssertEqual(model.friends.map(\.id), [backend.lea])
        XCTAssertFalse(model.friends[0].isDemo)
        do {
            try await model.addFriend(code: "NOPE2345")
            XCTFail("unknown code")
        } catch {
            XCTAssertEqual(error as? BackendError, .friendCodeNotFound)
        }
    }

    func testSentMessagesGoThroughTheOutboxAndWaitWhenOffline() async throws {
        let (model, backend) = try await signedInModel()
        backend.failSends = true
        model.sendText("Hallo Lea", to: backend.lea)
        await model.flushOutbox()
        XCTAssertEqual(model.messages(with: backend.lea).count, 1, "local first: in the chat at once")
        XCTAssertEqual(model.data.outbox.count, 1, "kept for later")

        backend.failSends = false
        await model.syncSocial()
        XCTAssertTrue(model.data.outbox.isEmpty)
        XCTAssertEqual(backend.sent.first?.body.text, "Hallo Lea")
        XCTAssertEqual(backend.sent.first?.recipientID, backend.lea)
        XCTAssertEqual(backend.sent.first?.senderID, backend.me)
    }

    func testDemoFriendsNeverReachTheServer() async throws {
        let model = AppModel(store: LocalStore(fileName: "test-\(UUID().uuidString).json"), data: AppData(), backend: FakeBackend())
        model.addDemoFriends()
        model.sendText("hi", to: model.friends[0].id)
        XCTAssertTrue(model.data.outbox.isEmpty)
    }

    func testReceivedPhotoCheckInArrivesClosedCountsForTheFlameAndIsDeletedOnTheServer() async throws {
        let (model, backend) = try await signedInModel()
        let id = UUID()
        let path = WireMessage.photoPath(sender: backend.lea, message: id)
        backend.photos[path] = UIGraphicsImageRenderer(size: CGSize(width: 8, height: 8)).jpegData(withCompressionQuality: 0.8) { ctx in
            UIColor.systemPink.setFill()
            ctx.fill(CGRect(x: 0, y: 0, width: 8, height: 8))
        }
        let wire = WireMessage(id: id, senderID: backend.lea, recipientID: backend.me, kind: "check_in",
                               body: .init(slot: .morning, title: "Skyr", emojis: "🥣", kcal: 320, protein: 30, dayProgress: 0.2),
                               photoPath: path, sentAt: Date())
        backend.queue = [wire, wire]

        await model.syncSocial()

        let messages = model.messages(with: backend.lea)
        XCTAssertEqual(messages.count, 1, "the same message twice is shown once")
        XCTAssertTrue(messages[0].isUnopened)
        XCTAssertNotNil(PhotoStore.image(messages[0].photoFile))
        XCTAssertEqual(model.news(with: backend.lea).total, 1)
        XCTAssertEqual(model.friendDays(for: backend.lea)[model.today]?.sentSlots, [.morning])
        XCTAssertTrue(backend.queue.isEmpty)
        XCTAssertTrue(backend.photos.isEmpty, "photo deleted on the server after delivery")

        // Open, close the chat: gone, photo file too – the flame record stays.
        let photo = try XCTUnwrap(messages[0].photoFile)
        model.open(messages[0].id)
        model.closeChat(with: backend.lea)
        XCTAssertTrue(model.messages(with: backend.lea).isEmpty)
        XCTAssertNil(PhotoStore.image(photo))
        XCTAssertEqual(model.friendDays(for: backend.lea)[model.today]?.sentSlots, [.morning])
    }

    func testSavedMessagesStayAndMySentFlameSlotsSurviveTheChat() async throws {
        let (model, backend) = try await signedInModel()
        model.sendText("merken", to: backend.lea)
        model.sendText("weg", to: backend.lea)
        let keep = try XCTUnwrap(model.messages(with: backend.lea).first)
        model.toggleSaved(keep.id)
        model.markChatSeen(with: backend.lea)
        model.closeChat(with: backend.lea)
        XCTAssertEqual(model.messages(with: backend.lea).map(\.id), [keep.id])
    }

    func testSignOutRemovesRealFriendsButKeepsTheDiary() async throws {
        let (model, backend) = try await signedInModel()
        model.addToDraft(DemoData.breakfast.compactMap { DemoData.item($0.0, $0.1) })
        model.sendDraft(to: [backend.lea])
        await model.signOut()
        XCTAssertNil(model.account)
        XCTAssertTrue(model.friends.isEmpty)
        XCTAssertTrue(model.data.messages.isEmpty)
        XCTAssertEqual(model.data.meals.count, 1)
    }

    func testBlockingRemovesTheFriendAndTheChat() async throws {
        let (model, backend) = try await signedInModel()
        model.sendText("hi", to: backend.lea)
        try await model.block(backend.lea)
        XCTAssertEqual(backend.blocked, [backend.lea])
        XCTAssertTrue(model.friends.isEmpty)
        XCTAssertTrue(model.data.messages.isEmpty)
        let report = model.reportURL(for: Friend(id: backend.lea, name: "Lea", colorIndex: 0, since: model.today))
        XCTAssertEqual(report?.scheme, "mailto")
    }

    func testFriendRemovedOnTheServerDisappearsHere() async throws {
        let (model, backend) = try await signedInModel()
        backend.friendList = []
        await model.syncSocial()
        XCTAssertTrue(model.friends.isEmpty)
    }
}
