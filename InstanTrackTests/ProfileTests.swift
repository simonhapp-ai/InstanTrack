import XCTest
import UIKit
import InstanTrackKit
@testable import InstanTrack

@MainActor
final class ProfileTests: XCTestCase {
    private func photo(_ width: CGFloat = 1200, _ height: CGFloat = 1800) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: CGSize(width: width, height: height), format: format).image { context in
            for index in 0..<60 {
                UIColor(hue: CGFloat(index) / 60, saturation: 1, brightness: 1, alpha: 1).setFill()
                context.fill(CGRect(x: 0, y: height / 60 * CGFloat(index), width: width, height: height / 60))
            }
        }
    }

    private func signedIn() async throws -> (AppModel, FakeBackend) {
        let backend = FakeBackend()
        let model = AppModel(store: LocalStore(fileName: "test-\(UUID().uuidString).json"), data: AppData(), backend: backend)
        try await model.signInWithGoogle()
        return (model, backend)
    }

    func testAPictureIsSmallAndSquare() throws {
        for image in [photo(), photo(4000, 500), photo(90, 90)] {
            let jpeg = try XCTUnwrap(AvatarStore.jpeg(from: image))
            let small = try XCTUnwrap(UIImage(data: jpeg))
            XCTAssertEqual(small.size.width, small.size.height)
            XCTAssertLessThanOrEqual(small.size.width, 320)
            XCTAssertLessThanOrEqual(jpeg.base64EncodedString().count, 80_000, "the server takes no more")
        }
    }

    func testThePictureIsHereAtOnceAndReachesTheServerLater() async throws {
        let (model, backend) = try await signedIn()
        backend.failSends = true
        model.setAvatar(photo())
        XCTAssertNotNil(model.myAvatar, "local first")
        await model.syncProfiles()
        XCTAssertTrue(model.data.avatarPending)
        backend.failSends = false
        await model.syncProfiles()
        XCTAssertFalse(model.data.avatarPending)
        XCTAssertNotNil(backend.avatars[backend.me])
        model.removeAvatar()
        await model.syncProfiles()
        XCTAssertNil(backend.avatars[backend.me])
        XCTAssertNil(model.myAvatar)
    }

    func testMyPictureComesBackWithTheAccountAndLeavesWithIt() async throws {
        let (model, backend) = try await signedIn()
        backend.avatars[backend.me] = AvatarStore.jpeg(from: photo())
        backend.profile = RemoteProfile(score: 7, avatarAt: "2026-12-26T10:00:00+00:00")
        await model.syncProfiles()
        XCTAssertNotNil(model.myAvatar)
        XCTAssertEqual(model.trackScore, 7)
        await model.signOut()
        XCTAssertNil(model.myAvatar)
        XCTAssertEqual(model.trackScore, 0)
    }

    func testFriendsPicturesAreLoadedOncePerVersion() async throws {
        let (model, backend) = try await signedIn()
        backend.avatars[backend.lea] = AvatarStore.jpeg(from: photo())
        backend.friendList = [RemoteFriend(id: backend.lea, displayName: "Lea", since: Date(), score: 42, avatarAt: "v1")]
        await model.syncSocial()
        await model.syncSocial()
        let lea = try XCTUnwrap(model.friends.first)
        XCTAssertEqual(lea.score, 42)
        XCTAssertEqual(backend.avatarLoads, 1)
        XCTAssertNotNil(AvatarStore.shared.image(AppModel.avatarKey(lea.id), version: lea.avatarAt))
        backend.friendList[0].avatarAt = "v2"
        await model.syncSocial()
        XCTAssertEqual(backend.avatarLoads, 2)
        XCTAssertFalse(AvatarStore.shared.has(AppModel.avatarKey(lea.id), version: "v1"), "the old one is gone")
    }

    func testAPhotoCountsForEveryPersonAlreadyWhileItWaits() async throws {
        let (model, backend) = try await signedIn()
        try await model.addFriend(code: "LEAA2345")
        backend.failSends = true
        model.addToDraft([LoggedFood(food: FoodLibrary.foods[0], amount: 100, origin: .photo)])
        model.sendDraft(to: [backend.lea])
        XCTAssertEqual(model.trackScore, 0, "no photo, no point")
        model.addToDraft([LoggedFood(food: FoodLibrary.foods[0], amount: 100, origin: .photo)])
        model.draftPhoto = photo()
        model.sendDraft(to: [backend.lea])
        XCTAssertEqual(model.trackScore, 1)
    }

    func testTheInviteOpensTheStorePageAndTheAppReadsItsLink() async throws {
        let (model, _) = try await signedIn()
        XCTAssertEqual(model.inviteLink(code: "K7PX4M2Q").absoluteString, "https://simonhapp-ai.github.io/InstanTrack/freund.html#K7PX4M2Q")
        model.handle(url: URL(string: "instantrack://freund/K7PX4M2Q")!)
        XCTAssertEqual(model.pendingFriendCode, "K7PX4M2Q")
        XCTAssertEqual(model.tab, .social)
    }

    func testOldServersAndOldFilesStillDecode() throws {
        let row = #"{"id":"0a000000-0000-4000-8000-0000000000a1","display_name":"Anna","since":0}"#
        let friend = try JSONDecoder().decode(RemoteFriend.self, from: Data(row.utf8))
        XCTAssertNil(friend.score)
        XCTAssertNil(friend.avatarAt)
    }
}
