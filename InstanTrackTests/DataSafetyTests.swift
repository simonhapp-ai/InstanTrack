import XCTest
import UIKit
import InstanTrackKit
@testable import InstanTrack

/// Nothing gets lost by being offline, and nothing stays behind that was deleted.
@MainActor
final class DataSafetyTests: XCTestCase {
    private func signedInModel() async throws -> (AppModel, FakeBackend) {
        let backend = FakeBackend()
        let model = AppModel(store: LocalStore(fileName: "test-\(UUID().uuidString).json"), data: AppData(), backend: backend)
        try await model.signInWithGoogle()
        try await model.addFriend(code: "LEAA2345")
        model.sendText("Hallo", to: backend.lea)
        model.mutate {
            $0.sentSlots[backend.lea] = [model.today.description: [.morning]]
            $0.friendDays[backend.lea] = [model.today.description: PersonDay(sentSlots: [.morning])]
        }
        return (model, backend)
    }

    func testOpeningTheAppOfflineChangesNothing() async throws {
        let (model, backend) = try await signedInModel()
        backend.isOffline = true
        await model.restoreAccount()
        XCTAssertNotNil(model.account)
        XCTAssertEqual(model.friends.map(\.id), [backend.lea])
        XCTAssertEqual(model.data.messages.count, 1)
        XCTAssertEqual(model.myDays(for: backend.lea).count, 1)
    }

    func testAnExpiredSessionBringsEverythingBackAfterSigningInAgain() async throws {
        let (model, backend) = try await signedInModel()
        backend.isSignedOut = true
        await model.restoreAccount()
        XCTAssertNil(model.account)
        XCTAssertTrue(model.friends.isEmpty)
        XCTAssertNotNil(model.data.formerAccountID)

        try await model.signInWithGoogle()
        XCTAssertEqual(model.friends.map(\.id), [backend.lea])
        XCTAssertEqual(model.messages(with: backend.lea).count, 1)
        XCTAssertEqual(model.myDays(for: backend.lea).count, 1)
        XCTAssertEqual(model.friendDays(for: backend.lea).count, 1)
        XCTAssertNil(model.data.formerAccountID)
    }

    func testSigningOutKeepsTheFlameButNotTheChat() async throws {
        let (model, backend) = try await signedInModel()
        await model.signOut()
        XCTAssertTrue(model.data.messages.isEmpty)
        try await model.signInWithGoogle()
        XCTAssertEqual(model.myDays(for: backend.lea).count, 1)
    }

    func testAnotherAccountOrADeletedOneLeavesNothing() async throws {
        let (model, backend) = try await signedInModel()
        backend.isSignedOut = true
        await model.restoreAccount()
        model.mutate { $0.formerAccountID = UUID() }
        backend.friendList = []
        try await model.signInWithGoogle()
        XCTAssertTrue(model.data.messages.isEmpty)
        XCTAssertTrue(model.data.sentSlots.isEmpty)
        XCTAssertTrue(model.data.friendDays.isEmpty)

        let (deleted, _) = try await signedInModel()
        try await deleted.deleteAccount()
        XCTAssertTrue(deleted.data.sentSlots.isEmpty)
        XCTAssertNil(deleted.data.formerAccountID)
    }

    func testBlockingRemovingAndRenamingOfflineSayThatTheyFailed() async throws {
        let (model, backend) = try await signedInModel()
        backend.isOffline = true
        do { try await model.block(backend.lea); XCTFail("must not look blocked") } catch {}
        do { try await model.removeFriend(backend.lea); XCTFail("would be back at the next sync") } catch {}
        XCTAssertEqual(model.friends.map(\.id), [backend.lea])
        XCTAssertEqual(model.myDays(for: backend.lea).count, 1)
        await model.rename(to: "Neu")
        XCTAssertEqual(model.account?.displayName, "Mo")
        XCTAssertTrue(model.toastIsWarning)
    }

    func testRecipientsAreThoseOfTheLastSentCheckInPlusTheChatYouComeFrom() {
        let model = AppModel(store: LocalStore(fileName: "test-\(UUID().uuidString).json"), data: AppData())
        model.addDemoFriends()
        let all = Set(model.friends.map(\.id)), one = model.friends[0].id, two = model.friends[1].id
        model.mutate { $0.meals = [] }
        XCTAssertEqual(model.suggestedRecipients, all, "the first time everybody")
        model.tab = .capture
        model.checkInFor = one
        XCTAssertEqual(model.suggestedRecipients, [one], "from a chat only that friend")
        model.checkInFor = nil
        func eat(_ friends: [UUID]) {
            model.addToDraft([LoggedFood(food: FoodLibrary.foods[0], amount: 100, origin: .search)])
            model.sendDraft(to: friends)
        }
        eat([one])
        eat([])
        XCTAssertEqual(model.suggestedRecipients, [one], "a meal only for the diary must not select everybody")
        model.checkInFor = two
        model.tab = .capture
        XCTAssertEqual(model.suggestedRecipients, [one, two])
        model.tab = .diary
        XCTAssertEqual(model.suggestedRecipients, [one])
    }

    func testADeletedMealTakesItsPhotoAlong() throws {
        let model = AppModel(store: LocalStore(fileName: "test-\(UUID().uuidString).json"), data: AppData())
        model.draftPhoto = DemoData.previewPhoto("🍳")
        model.addToDraft([LoggedFood(food: FoodLibrary.foods[0], amount: 100, origin: .search)])
        model.sendDraft(to: [])
        let meal = try XCTUnwrap(model.data.meals.first)
        XCTAssertNotNil(PhotoStore.image(meal.photoFile))
        model.deleteMeal(meal.id)
        XCTAssertNotNil(PhotoStore.image(meal.photoFile), "as long as Rückgängig is offered")
        model.forgetDeletedMeal() // the toast is over, or the app went to the background
        XCTAssertNil(PhotoStore.image(meal.photoFile))
    }
}
