import AVFoundation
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
        XCTAssertTrue(model.needsAIAnswer)
        var result = await model.recognizeOnServer(photo)
        XCTAssertNil(result, "not asked yet")
        model.setPhotoAIConsent(false)
        XCTAssertTrue(model.needsAIAnswer, "spoken text is still open")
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
        // The table's values win over the AI's.
        let entry = FoodResolver.resolve(result ?? [], known: [], origin: .photo).first
        XCTAssertEqual(entry?.food.source, .table)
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

    func testOfflineAndEmptyAnswersAreNoResult() async throws {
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

    func testTheAppKnowsWhyThereIsNoAIResult() async throws {
        func gap(_ model: AppModel) async -> ServerPhotoGap? {
            if case .failure(let reason) = await model.scanOnServer(.photo(photo)) { reason } else { nil }
        }
        let (guest, _) = try await makeModel(signedIn: false)
        var reason = await gap(guest)
        XCTAssertEqual(reason, .noAccount)
        let (model, backend) = try await makeModel()
        reason = await gap(model)
        XCTAssertEqual(reason, .notAsked)
        model.setPhotoAIConsent(false)
        reason = await gap(model)
        XCTAssertEqual(reason, .declined)
        model.setPhotoAIConsent(true)
        backend.photoError = URLError(.notConnectedToInternet)
        reason = await gap(model)
        XCTAssertEqual(reason, .failed)
        backend.photoError = nil
        backend.foods = []
        reason = await gap(model)
        XCTAssertEqual(reason, .nothingFound)
        backend.photoError = BackendError.dailyLimit
        _ = await gap(model)
        reason = await gap(model)
        XCTAssertEqual(reason, .dailyLimit)
    }

    func testTheWholeSpokenTextIsRead() async throws {
        let (model, backend) = try await makeModel()
        let monologue = (1...200).map { "Teil \($0) war Brot mit Käse." }.joined(separator: " ")
        model.setPhotoAIConsent(true)
        guard case .failure(.notAsked) = await model.scanOnServer(.text(monologue)) else { return XCTFail("a yes to photos is no yes to texts") }
        XCTAssertTrue(backend.readTexts.isEmpty)
        model.answerAIConsent(true, for: .text(""))
        guard case .success(let foods) = await model.scanOnServer(.text(monologue)) else { return XCTFail("not read") }
        XCTAssertEqual(backend.readTexts, [monologue], "never cut")
        XCTAssertEqual(foods.first?.name, "Banane")
        XCTAssertTrue(backend.scannedPhotos.isEmpty)
    }

    func testOneAnswerNeverOverridesTheOther() async throws {
        let (model, _) = try await makeModel()
        model.setPhotoAIConsent(false)
        model.answerAIConsent(true, for: .text(""))
        XCTAssertEqual(model.data.photoAIConsent, false)
        XCTAssertEqual(model.data.textAIConsent, true)
        let (fresh, _) = try await makeModel()
        fresh.answerAIConsent(true, for: .photo(photo))
        XCTAssertEqual(fresh.data.textAIConsent, true, "the card names both")
    }

    func testSaidAmountsStayUnsaidOnesLearn() async throws {
        let (model, _) = try await makeModel()
        var rice = FoodResolver.resolve([RecognizedFood(name: "Reis", grams: 100, kcalPer100: 130)], known: [], origin: .photo, learner: PortionLearner())[0]
        rice.amount = 200
        rice.amountIsEstimate = false
        model.addToDraft([rice])
        model.sendDraft(to: [])
        func spoken(low: Double, high: Double) -> LoggedFood {
            FoodResolver.resolve([RecognizedFood(name: "Reis", grams: 100, kcalPer100: 130, low: low, high: high)], known: [], origin: .voice, learner: model.portionLearner)[0]
        }
        XCTAssertEqual(spoken(low: 100, high: 100).amount, 100, "said")
        XCTAssertEqual(spoken(low: 70, high: 130).amount, 141, "only guessed")
        XCTAssertEqual(spoken(low: 70, high: 130).origin, .voice)
    }

    func testSeveralEggsKeepTheAIsAmountAndTheTablesValues() throws {
        let eggs = RecognizedFood(name: "Rührei", grams: 210, kcalPer100: 160, low: 150, high: 280)
        let entry = FoodResolver.resolve([eggs], known: [], origin: .voice, learner: PortionLearner())[0]
        XCTAssertEqual(entry.amount, 210, "never pressed into a standard portion")
        XCTAssertEqual(entry.food.source, .table)
        // A food only the big table knows.
        let gratin = FoodResolver.resolve([RecognizedFood(name: "Kohlrabi gekocht", grams: 150, kcalPer100: 25)], known: [], origin: .photo)[0]
        XCTAssertTrue(gratin.food.id.hasPrefix("bls:"), gratin.food.id)
        XCTAssertGreaterThan(gratin.food.per100.micros.count, 10)
    }

    func testAWholeDayFits() throws {
        let day = (1...28).map { RecognizedFood(name: "Speise \($0)", grams: 100) }
        XCTAssertEqual(try RecognizedFood.validated(day).count, 28)
    }

    func testAudioWaitsUntilTheRecogniserIsThere() {
        let feed = AudioFeed(), seen = Counter()
        let format = AVAudioFormat(standardFormatWithSampleRate: 16_000, channels: 1)!
        let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 16)!
        for _ in 0..<5 { feed.append(buffer) }
        let first = feed.connect { _ in seen.add() }
        XCTAssertEqual(seen.value, 5)
        feed.append(buffer)
        feed.hold(first)
        for _ in 0..<3 { feed.append(buffer) }
        XCTAssertEqual(seen.value, 6)
        feed.connect { _ in seen.add() }
        feed.hold(first)
        feed.append(buffer)
        XCTAssertEqual(seen.value, 10, "an old recogniser cannot disconnect the new one")
    }

    func testAudioOfAFailedRecogniserIsPlayedAgain() {
        let feed = AudioFeed(), broken = Counter(), working = Counter()
        let buffer = AVAudioPCMBuffer(pcmFormat: AVAudioFormat(standardFormatWithSampleRate: 16_000, channels: 1)!, frameCapacity: 16)!
        for _ in 0..<2 { feed.append(buffer) }
        let first = feed.connect { _ in broken.add() }
        for _ in 0..<3 { feed.append(buffer) }
        feed.hold(first, replay: true)
        feed.append(buffer)
        let second = feed.connect { _ in working.add() }
        XCTAssertEqual(working.value, 6, "from the very first moment")
        feed.confirm(second)
        feed.hold(second, replay: true)
        feed.connect { _ in working.add() }
        XCTAssertEqual(working.value, 6, "nothing twice once it worked")
    }

    func testSigningOutForgetsTheConsent() async throws {
        let (model, _) = try await makeModel()
        model.setPhotoAIConsent(true)
        await model.signOut()
        XCTAssertNil(model.data.photoAIConsent)
        XCTAssertNil(model.data.textAIConsent)
    }

    func testDishesTheLibraryDoesNotKnowKeepTheEstimate() {
        let nigiri = RecognizedFood(name: "Lachs-Nigiri", grams: 40, kcalPer100: 160)
        let estimated = FoodResolver.resolve([nigiri], known: [], origin: .photo)[0]
        XCTAssertEqual(estimated.food.name, "Lachs-Nigiri")
        XCTAssertEqual(estimated.food.source, .aiEstimate)
        // Without own values the closest library food is better than "?".
        let bare = RecognizedFood(name: "Lachs-Nigiri", grams: 40)
        XCTAssertEqual(FoodResolver.resolve([bare], known: [], origin: .photo)[0].food.source, .table)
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

    /// The real answer for a curry plate with crispy chicken: 790 kcal by the AI, once logged as 663.
    static let curry = [
        RecognizedFood(name: "Reis", grams: 200, kcalPer100: 130, proteinPer100: 2.7, carbsPer100: 28, fatPer100: 0.3, low: 150, high: 250),
        RecognizedFood(name: "Hähnchen", grams: 150, kcalPer100: 250, proteinPer100: 25, carbsPer100: 10, fatPer100: 12, low: 120, high: 180),
        RecognizedFood(name: "Gemüse", grams: 100, kcalPer100: 35, proteinPer100: 1, carbsPer100: 7, fatPer100: 0.2, low: 75, high: 125),
        RecognizedFood(name: "Currysoße", grams: 100, kcalPer100: 120, proteinPer100: 1, carbsPer100: 5, fatPer100: 10, low: 75, high: 125),
    ]

    func testTheAppDoesNotShrinkTheMeal() {
        let entries = FoodResolver.resolve(Self.curry, known: [], origin: .photo, learner: PortionLearner())
        XCTAssertEqual(entries[1].food.name, "Hähnchen, frittiert")
        let sauce = RecognizedFood(name: "currysoße mit Kokosmilch", grams: 180, kcalPer100: 130)
        XCTAssertEqual(FoodResolver.resolve([sauce], known: [], origin: .photo)[0].food.name, "Currysoße mit Kokosmilch")
        XCTAssertEqual(entries.compactMap(\.nutrients.kcal).reduce(0, +), 790, accuracy: 20)
    }

    func testPartsRangesAndGuessesArrive() throws {
        let json = #"{"foods":[{"name":"Feta","grams":40,"min":25,"max":70,"sure":true},{"name":"Olivenöl","grams":10,"min":5,"max":20,"sure":false}]}"#
        let foods = try RecognizedFood.validated(JSONDecoder().decode(FoodPhotoAnswer.self, from: Data(json.utf8)).foods.map(\.recognized))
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

nonisolated private final class Counter: @unchecked Sendable {
    private(set) var value = 0
    func add() { value += 1 }
}
