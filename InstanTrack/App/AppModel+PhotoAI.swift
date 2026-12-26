import UIKit
import InstanTrackKit

/// Why the server did not recognise the food.
enum ServerPhotoGap: Error, Equatable {
    case noAccount, notAsked, declined, dailyLimit, nothingFound, failed
}

/// What the AI looks at: a photo, or what you said (or typed).
enum MealInput {
    case photo(UIImage)
    case text(String)

    var isPhoto: Bool { if case .photo = self { true } else { false } }
}

/// Food photos and spoken food on the server (Gemma 4 on Cloudflare, edge function `food-photo`): knows amounts too, on
/// every iPhone. Needs the Instan account (fair daily share) and an explicit yes. There is no second, weaker AI: when it is not
/// used, the app says why (`ServerPhotoGap`) and what to do – it never guesses instead.
extension AppModel {
    var serverPhotosAvailable: Bool { data.account != nil && (backend != nil || UIPreview.name?.hasSuffix("-consent") == true || UIPreview.name == "profile-open") }
    var usesServerPhotos: Bool { serverPhotosAvailable && data.photoAIConsent == true }
    var usesServerTexts: Bool { serverPhotosAvailable && data.textAIConsent == true }
    /// Asked once, right after signing in (`AIConsentPage`). Still open → red mark on the profile (`OpenPoint`).
    var needsAIAnswer: Bool { serverPhotosAvailable && (data.photoAIConsent == nil || data.textAIConsent == nil) }

    func setPhotoAIConsent(_ allowed: Bool) { mutate { $0.photoAIConsent = allowed } }
    func setTextAIConsent(_ allowed: Bool) { mutate { $0.textAIConsent = allowed } }

    /// The one question at the start names photos and text, so the answer counts for both.
    func answerAIConsent(_ allowed: Bool) {
        mutate { ($0.photoAIConsent, $0.textAIConsent) = (allowed, allowed) }
    }

    /// The answer on the card, which names photo and text: it never overrides an earlier answer to the other one.
    func answerAIConsent(_ allowed: Bool, for input: MealInput) {
        mutate {
            $0.photoAIConsent = input.isPhoto ? allowed : ($0.photoAIConsent ?? allowed)
            $0.textAIConsent = input.isPhoto ? ($0.textAIConsent ?? allowed) : allowed
        }
    }

    /// What the diary teaches about portions (your corrections and usual amounts) – only on this phone.
    var portionLearner: PortionLearner {
        PortionLearner(history: data.meals.sorted { $0.date < $1.date }.flatMap(\.items))
    }

    /// nil = not allowed, offline, limit reached or nothing recognised.
    func recognizeOnServer(_ photo: UIImage) async -> [RecognizedFood]? { try? await scanOnServer(.photo(photo)).get() }

    func scanOnServer(_ input: MealInput) async -> Result<[RecognizedFood], ServerPhotoGap> {
        guard data.account != nil else { return .failure(.noAccount) }
        guard let consent = input.isPhoto ? data.photoAIConsent : data.textAIConsent else { return .failure(.notAsked) }
        guard consent else { return .failure(.declined) }
        guard now() >= serverPhotosPausedUntil else { return .failure(.dailyLimit) }
        guard let backend else { return .failure(.failed) }
        do {
            let foods: [RecognizedFood]
            switch input {
            case .photo(let photo):
                guard let jpeg = PhotoStore.serverJPEG(photo) else { return .failure(.failed) }
                foods = try await backend.recognizeFood(jpeg: jpeg)
            case .text(let text):
                foods = try await backend.recognizeFood(text: text)
            }
            return .success(try RecognizedFood.validated(foods))
        } catch BackendError.dailyLimit {
            // Cloudflare and our counter start again at midnight UTC – until then nothing leaves the phone for nothing.
            serverPhotosPausedUntil = Self.nextUTCMidnight(after: now())
            return .failure(.dailyLimit)
        } catch FoodAIError.nothingFound {
            return .failure(.nothingFound)
        } catch {
            return .failure(.failed)
        }
    }

    static func nextUTCMidnight(after date: Date) -> Date {
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = .gmt
        return utc.date(byAdding: .day, value: 1, to: utc.startOfDay(for: date)) ?? date.addingTimeInterval(86_400)
    }
}
