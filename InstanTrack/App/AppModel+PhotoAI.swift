import UIKit
import InstanTrackKit

/// Food photos on the server (Gemma 4 on Cloudflare, edge function `food-photo`): knows amounts too, on every iPhone.
/// Needs the Instan account (fair daily share) and an explicit yes. Any failure is silent – the iPhone's own
/// recognition takes over.
extension AppModel {
    var serverPhotosAvailable: Bool { data.account != nil && (backend != nil || UIPreview.name == "photo-consent") }
    var usesServerPhotos: Bool { serverPhotosAvailable && data.photoAIConsent == true }
    /// Not asked yet: a card below the result, never a pop-up in the flow.
    var shouldOfferServerPhotos: Bool { serverPhotosAvailable && data.photoAIConsent == nil }

    func setPhotoAIConsent(_ allowed: Bool) { mutate { $0.photoAIConsent = allowed } }

    /// What the diary teaches about portions (your corrections and usual amounts) – only on this phone.
    var portionLearner: PortionLearner {
        PortionLearner(history: data.meals.sorted { $0.date < $1.date }.flatMap(\.items))
    }

    /// nil = not allowed, offline, limit reached or nothing recognised.
    func recognizeOnServer(_ photo: UIImage) async -> [RecognizedFood]? {
        guard usesServerPhotos, let backend, now() >= serverPhotosPausedUntil, let jpeg = PhotoStore.serverJPEG(photo) else { return nil }
        do {
            return try AppleFoodAI.validated(try await backend.recognizeFood(jpeg: jpeg))
        } catch BackendError.dailyLimit {
            // Cloudflare and our counter start again at midnight UTC – until then no photo leaves the phone for nothing.
            serverPhotosPausedUntil = Self.nextUTCMidnight(after: now())
            return nil
        } catch {
            return nil
        }
    }

    static func nextUTCMidnight(after date: Date) -> Date {
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = .gmt
        return utc.date(byAdding: .day, value: 1, to: utc.startOfDay(for: date)) ?? date.addingTimeInterval(86_400)
    }
}
