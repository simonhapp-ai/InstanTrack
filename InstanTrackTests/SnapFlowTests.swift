import XCTest
import InstanTrackKit
@testable import InstanTrack

@MainActor
final class SnapFlowTests: XCTestCase {
    private func signedIn() async throws -> (AppModel, FakeBackend) {
        let backend = FakeBackend()
        let model = AppModel(store: LocalStore(fileName: "test-\(UUID().uuidString).json"), data: AppData(), backend: backend)
        try await model.signInWithGoogle()
        return (model, backend)
    }

    private func wire(_ backend: FakeBackend, _ kind: String, _ body: WireMessage.Body, minute: Double) -> WireMessage {
        WireMessage(id: UUID(), senderID: backend.lea, recipientID: backend.me, kind: kind, body: body, photoPath: nil,
                    sentAt: Date(timeIntervalSinceNow: minute * 60 - 3600))
    }

    func testCheckInsWaitAsCardsAndMessagesAreSeenWithTheChat() async throws {
        let (model, backend) = try await signedIn()
        try await model.addFriend(code: "LEAA2345")
        backend.queue = [
            wire(backend, "check_in", .init(slot: .midday, title: "Reis", origin: "voice"), minute: 2),
            wire(backend, "text", .init(text: "Hi"), minute: 1),
            wire(backend, "check_in", .init(slot: .morning, title: "Skyr", origin: "barcode"), minute: 0),
        ]
        await model.syncSocial()
        XCTAssertEqual(model.news(with: backend.lea), ChatNews(snaps: 2, texts: 1))
        let snaps = model.newSnaps(with: backend.lea)
        XCTAssertEqual(snaps.count, 2)
        XCTAssertLessThan(snaps[0].date, snaps[1].date, "oldest first")

        // Skipped with the arrow: the message is read, the check-ins stay new, also after closing the chat.
        model.markChatSeen(with: backend.lea)
        model.closeChat(with: backend.lea)
        XCTAssertEqual(model.news(with: backend.lea), ChatNews(snaps: 2, texts: 0))

        // One card seen, then stopped: only the other one is still new, the first is still in the chat.
        model.open(snaps[0].id)
        XCTAssertEqual(model.newSnaps(with: backend.lea).map(\.id), [snaps[1].id])
        XCTAssertEqual(model.messages(with: backend.lea).count, 2)
        model.closeChat(with: backend.lea)
        XCTAssertEqual(model.messages(with: backend.lea).map(\.id), [snaps[1].id])
    }

    func testTheAIIsAskedOnceForPhotosAndTextTogether() async throws {
        let (model, _) = try await signedIn()
        XCTAssertTrue(model.needsAIAnswer)
        XCTAssertTrue(model.openPoints.contains(.ai))
        model.answerAIConsent(false)
        XCTAssertFalse(model.needsAIAnswer, "a no is an answer")
        XCTAssertFalse(model.openPoints.contains(.ai))
        XCTAssertFalse(model.usesServerPhotos || model.usesServerTexts)
        model.answerAIConsent(true)
        XCTAssertTrue(model.usesServerPhotos && model.usesServerTexts)
        await model.signOut()
        XCTAssertFalse(model.openPoints.contains(.ai), "nothing to answer without an account")
    }

    func testAMissingGoalIsAnOpenPoint() {
        let model = AppModel(store: LocalStore(fileName: "test-\(UUID().uuidString).json"), data: AppData())
        XCTAssertTrue(model.openPoints.contains(.goal))
        var profile = BodyProfile()
        profile.everyday = .standing
        model.update(goals: .standard, profile: profile)
        XCTAssertFalse(model.openPoints.contains(.goal))
    }
}
