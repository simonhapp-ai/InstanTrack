import XCTest
import InstanTrackKit
@testable import InstanTrack

@MainActor
final class ServerPhotoTests: XCTestCase {
    private let photo = UIGraphicsImageRenderer(size: CGSize(width: 2400, height: 1800)).image { context in
        UIColor.orange.setFill()
        context.fill(CGRect(x: 0, y: 0, width: 2400, height: 1800))
    }

    private func makeModel(signedIn: Bool = true) async throws -> (AppModel, FakeBackend) {
        let backend = FakeBackend()
        backend.foods = [RecognizedFood(name: "Banane", grams: 120, kcalPer100: 95)]
        let model = AppModel(store: LocalStore(fileName: "test-\(UUID().uuidString).json"), data: AppData(), backend: backend)
        if signedIn { try await model.signInWithGoogle() }
        return (model, backend)
    }

    func testNoPhotoLeavesThePhoneWithoutAccountAndConsent() async throws {
        let (guest, guestBackend) = try await makeModel(signedIn: false)
        guest.setPhotoAIConsent(true)
        let guestResult = await guest.recognizeOnServer(photo)
        XCTAssertNil(guestResult)
        XCTAssertTrue(guestBackend.scannedPhotos.isEmpty)

        let (model, backend) = try await makeModel()
        XCTAssertTrue(model.shouldOfferServerPhotos)
        var result = await model.recognizeOnServer(photo)
        XCTAssertNil(result, "not asked yet")
        model.setPhotoAIConsent(false)
        XCTAssertFalse(model.shouldOfferServerPhotos, "asked once")
        result = await model.recognizeOnServer(photo)
        XCTAssertNil(result)
        XCTAssertTrue(backend.scannedPhotos.isEmpty)
    }

    func testWithConsentTheSmallPhotoIsRecognised() async throws {
        let (model, backend) = try await makeModel()
        model.setPhotoAIConsent(true)
        let result = await model.recognizeOnServer(photo)
        XCTAssertEqual(result?.first?.name, "Banane")
        let sent = try XCTUnwrap(backend.scannedPhotos.first)
        XCTAssertLessThanOrEqual(sent.count, 380_000)
        XCTAssertLessThanOrEqual(try XCTUnwrap(UIImage(data: sent)).size.width, 1024)
        // The library's values win over the AI's.
        let entry = FoodResolver.resolve(result ?? [], known: [], origin: .photo).first
        XCTAssertEqual(entry?.food.source, .library)
        XCTAssertEqual(entry?.amount, 120)
        XCTAssertEqual(entry?.amountIsEstimate, true)
    }

    func testDailyLimitPausesUntilMidnightUTC() async throws {
        let (model, backend) = try await makeModel()
        var now = ISO8601DateFormatter().date(from: "2026-12-23T20:00:00Z")!
        model.now = { now }
        model.setPhotoAIConsent(true)
        backend.photoError = BackendError.dailyLimit
        _ = await model.recognizeOnServer(photo)
        _ = await model.recognizeOnServer(photo)
        XCTAssertEqual(backend.scannedPhotos.count, 1, "no second upload for nothing")
        now = ISO8601DateFormatter().date(from: "2026-12-24T00:00:01Z")!
        backend.photoError = nil
        let result = await model.recognizeOnServer(photo)
        XCTAssertNotNil(result)
    }

    func testOfflineAndEmptyAnswersFallBack() async throws {
        let (model, backend) = try await makeModel()
        model.setPhotoAIConsent(true)
        backend.photoError = URLError(.notConnectedToInternet)
        var result = await model.recognizeOnServer(photo)
        XCTAssertNil(result)
        backend.photoError = nil
        backend.foods = []
        result = await model.recognizeOnServer(photo)
        XCTAssertNil(result)
        XCTAssertEqual(backend.scannedPhotos.count, 2, "a normal error does not pause")
    }

    func testSigningOutForgetsTheConsent() async throws {
        let (model, _) = try await makeModel()
        model.setPhotoAIConsent(true)
        await model.signOut()
        XCTAssertNil(model.data.photoAIConsent)
    }

    func testDishesTheLibraryDoesNotKnowKeepTheEstimate() {
        let nigiri = RecognizedFood(name: "Lachs-Nigiri", grams: 40, kcalPer100: 160)
        let estimated = FoodResolver.resolve([nigiri], known: [], origin: .photo)[0]
        XCTAssertEqual(estimated.food.name, "Lachs-Nigiri")
        XCTAssertEqual(estimated.food.source, .aiEstimate)
        // Without own values the closest library food is better than "?".
        let bare = RecognizedFood(name: "Lachs-Nigiri", grams: 40)
        XCTAssertEqual(FoodResolver.resolve([bare], known: [], origin: .photo)[0].food.source, .library)
    }

    func testYourCorrectionsReachTheNextPhoto() async throws {
        let (model, _) = try await makeModel()
        let rice = RecognizedFood(name: "Reis", grams: 100, kcalPer100: 130)
        func next() -> LoggedFood { FoodResolver.resolve([rice], known: [], origin: .photo, learner: model.portionLearner)[0] }
        var entry = next()
        XCTAssertEqual(entry.amount, 100)
        entry.amount = 200
        entry.amountIsEstimate = false
        model.addToDraft([entry])
        model.sendDraft(to: [])
        XCTAssertEqual(next().amount, 141)
        // A spoken amount is never changed.
        XCTAssertEqual(FoodResolver.resolve([rice], known: [], origin: .voice)[0].amount, 100)
    }

    func testPartsRangesAndGuessesArrive() throws {
        let json = #"{"foods":[{"name":"Feta","grams":40,"min":25,"max":70,"sure":true},{"name":"Olivenöl","grams":10,"min":5,"max":20,"sure":false}]}"#
        let foods = try AppleFoodAI.validated(JSONDecoder().decode(FoodPhotoAnswer.self, from: Data(json.utf8)).foods.map(\.recognized))
        XCTAssertEqual(foods.map(\.isSure), [true, false])
        XCTAssertEqual(foods[0].low, 25)
        XCTAssertEqual(foods[0].high, 70)
    }

    func testDecodesTheServerAnswer() throws {
        let json = #"{"success":true,"model":"m","foods":[{"name":"Reis","grams":180,"kcal":130,"protein":2.7,"carbs":28,"fat":null}]}"#
        let food = try XCTUnwrap(JSONDecoder().decode(FoodPhotoAnswer.self, from: Data(json.utf8)).foods.first?.recognized)
        XCTAssertEqual(food, RecognizedFood(name: "Reis", grams: 180, kcalPer100: 130, proteinPer100: 2.7, carbsPer100: 28, fatPer100: nil))
    }
}
