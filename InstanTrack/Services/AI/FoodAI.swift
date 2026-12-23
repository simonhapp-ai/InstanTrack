import Foundation
import UIKit
import InstanTrackKit
#if canImport(FoundationModels)
import FoundationModels
#endif

/// What an AI saw/heard: a food name, an amount and – only as a last resort – an estimate per 100 g.
nonisolated struct RecognizedFood: Sendable, Hashable {
    var name: String
    var grams: Double
    var kcalPer100: Double?
    var proteinPer100: Double?
    var carbsPer100: Double?
    var fatPer100: Double?
    /// Realistic range of the amount, when the photo leaves room.
    var low: Double?
    var high: Double?
    /// false = only suspected (hidden oil, unclear item): offered, not put on the plate.
    var isSure = true
}

nonisolated enum FoodAIError: LocalizedError {
    case unavailable(String)
    case nothingFound

    var errorDescription: String? {
        switch self {
        case .unavailable(let reason): reason
        case .nothingFound: "Ich konnte darauf kein Essen erkennen. Such es oder sprich es ein."
        }
    }
}

/// Photo/text → foods. AI is optional: the app works without it (library, barcode, on-device parser).
protocol FoodRecognizer {
    var availability: FoodAIAvailability { get }
    func recognize(photo: UIImage) async throws -> [RecognizedFood]
    func recognize(text: String) async throws -> [RecognizedFood]
}

enum FoodAIAvailability: Equatable {
    case ready
    case unavailable(String)

    var isReady: Bool { self == .ready }
}

/// Apple Intelligence on the device (Foundation Models): free, private, offline.
/// Text needs iOS 26, photos iOS 27 (image attachments). Other iPhones: `AppModel+PhotoAI` (server) or `VisionFoodClassifier`.
struct AppleFoodAI: FoodRecognizer {
    static let instructions = """
    Du hilfst in einer Kalorien-App. Erkenne jedes einzelne Lebensmittel oder Getränk und schätze die gegessene Menge in Gramm \
    (Getränke in Milliliter). Was man getrennt sehen kann, ist ein eigener Eintrag: Salat, Bowl, Teller und belegtes Brot in \
    ihre Teile zerlegen (Blattsalat, Tomate, Feta, Dressing). Pizza, Burger, Suppe oder Curry bleiben ein Eintrag. \
    Verwende kurze deutsche Namen in der Einzahl wie "Haferflocken", "Banane", "Hähnchenbrust". \
    Gib Nährwerte pro 100 g nur an, wenn du dir sicher bist. Erfinde nichts, was nicht zu sehen oder gesagt ist.
    """

    var availability: FoodAIAvailability {
        #if canImport(FoundationModels)
        if #available(iOS 26.0, *) {
            switch SystemLanguageModel.default.availability {
            case .available: return .ready
            case .unavailable(.deviceNotEligible): return .unavailable("Dieses iPhone unterstützt Apple Intelligence nicht.")
            case .unavailable(.appleIntelligenceNotEnabled): return .unavailable("Apple Intelligence ist ausgeschaltet (Einstellungen).")
            case .unavailable(.modelNotReady): return .unavailable("Apple Intelligence lädt noch – versuch es gleich nochmal.")
            case .unavailable: return .unavailable("Apple Intelligence ist gerade nicht verfügbar.")
            }
        }
        #endif
        return .unavailable("Die KI braucht iOS 26 oder neuer.")
    }

    var supportsPhotos: Bool {
        if #available(iOS 27.0, *) { return availability.isReady }
        return false
    }

    func recognize(text: String) async throws -> [RecognizedFood] {
        #if canImport(FoundationModels)
        if #available(iOS 26.0, *), availability.isReady {
            let session = LanguageModelSession(instructions: Self.instructions)
            let response = try await session.respond(to: "Was wurde gegessen oder getrunken? Text: \(text.prefix(2000))",
                                                     generating: AIMeal.self)
            return try Self.validated(response.content.foods.map(\.raw))
        }
        #endif
        throw FoodAIError.unavailable(availabilityText)
    }

    func recognize(photo: UIImage) async throws -> [RecognizedFood] {
        #if canImport(FoundationModels)
        if #available(iOS 27.0, *), availability.isReady, let cgImage = photo.resized(maxSide: 1024).cgImage {
            let session = LanguageModelSession(instructions: Self.instructions)
            let response = try await session.respond(generating: AIMeal.self) {
                "Welche Lebensmittel sind auf dem Foto und wie viel davon?"
                Attachment(cgImage, orientation: photo.imageOrientation.cgOrientation)
            }
            return try Self.validated(response.content.foods.map(\.raw))
        }
        #endif
        throw FoodAIError.unavailable(supportsPhotos ? availabilityText : "Fotos erkennt die KI auf dem Gerät ab iOS 27.")
    }

    private var availabilityText: String {
        if case .unavailable(let reason) = availability { return reason }
        return "Die KI ist gerade nicht verfügbar."
    }

    /// Drops nonsense: empty names, impossible amounts and values (no invented data reaches the log).
    static func validated(_ foods: [RecognizedFood]) throws -> [RecognizedFood] {
        let result = foods.prefix(15).compactMap { food -> RecognizedFood? in
            let name = food.name.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !name.isEmpty, name.count <= 60, food.grams > 0, food.grams <= 3000 else { return nil }
            func plausible(_ value: Double?, max: Double) -> Double? { value.flatMap { $0 >= 0 && $0 <= max ? $0 : nil } }
            return RecognizedFood(name: name, grams: food.grams.rounded(),
                                  kcalPer100: plausible(food.kcalPer100, max: 900), proteinPer100: plausible(food.proteinPer100, max: 100),
                                  carbsPer100: plausible(food.carbsPer100, max: 100), fatPer100: plausible(food.fatPer100, max: 100),
                                  low: food.low, high: food.high, isSure: food.isSure)
        }
        guard !result.isEmpty else { throw FoodAIError.nothingFound }
        return result
    }
}

#if canImport(FoundationModels)
@available(iOS 26.0, *)
@Generable
struct AIMeal {
    @Guide(description: "Jedes erkannte Lebensmittel einzeln")
    var foods: [AIFood]
}

@available(iOS 26.0, *)
@Generable
struct AIFood {
    @Guide(description: "Kurzer deutscher Name, z. B. Banane")
    var name: String
    @Guide(description: "Geschätzte Menge in Gramm bzw. Milliliter")
    var grams: Double
    @Guide(description: "Wie wenig es realistisch sein kann")
    var minGrams: Double?
    @Guide(description: "Wie viel es realistisch sein kann")
    var maxGrams: Double?
    @Guide(description: "false, wenn das Lebensmittel nur vermutet wird, z. B. nicht sichtbares Öl")
    var isClearlyThere: Bool
    var kcalPer100g: Double?
    var proteinPer100g: Double?
    var carbsPer100g: Double?
    var fatPer100g: Double?

    var raw: RecognizedFood {
        RecognizedFood(name: name, grams: grams, kcalPer100: kcalPer100g, proteinPer100: proteinPer100g,
                       carbsPer100: carbsPer100g, fatPer100: fatPer100g,
                       low: minGrams, high: maxGrams, isSure: isClearlyThere)
    }
}
#endif

extension UIImage.Orientation {
    nonisolated var cgOrientation: CGImagePropertyOrientation {
        switch self {
        case .up: .up
        case .down: .down
        case .left: .left
        case .right: .right
        case .upMirrored: .upMirrored
        case .downMirrored: .downMirrored
        case .leftMirrored: .leftMirrored
        case .rightMirrored: .rightMirrored
        @unknown default: .up
        }
    }
}

/// Turns AI/parser output into log entries. The library wins over AI values when it knows exactly this food; a loose match
/// ("Nudeln mit Pesto" → "Nudeln") is only better than nothing, so it counts when the AI gave no energy.
enum FoodResolver {
    /// With a `learner` (photos) your corrections and usual amounts adjust the AI's guess; a spoken amount is taken as said.
    static func resolve(_ recognized: [RecognizedFood], known: [FoodItem], origin: CaptureOrigin, learner: PortionLearner? = nil) -> [LoggedFood] {
        func entry(_ item: FoodItem, _ food: RecognizedFood) -> LoggedFood {
            learner?.entry(for: item, grams: food.grams, low: food.low, high: food.high)
                ?? LoggedFood(food: item, amount: food.grams, amountIsEstimate: true, origin: origin)
        }
        return recognized.map { food in
            let foods = FoodLibrary.foods + known
            if let match = food.kcalPer100 == nil ? FoodLibrary.bestMatch(food.name, in: foods) : FoodLibrary.exactMatch(food.name, in: foods) {
                return entry(match, food)
            }
            let estimate = FoodItem(id: "ai:\(TextNormalizer.normalize(food.name))", name: food.name.capitalized(with: Locale(identifier: "de_DE")),
                                    emoji: "🍽️", category: .dish,
                                    per100: Nutrients(kcal: food.kcalPer100, protein: food.proteinPer100, carbs: food.carbsPer100, fat: food.fatPer100),
                                    portions: [Portion(name: "Portion", amount: food.grams)], source: .aiEstimate)
            return entry(estimate, food)
        }
    }

    /// On-device parser result → entries (only understood pieces).
    static func resolve(_ parsed: [ParsedFood], origin: CaptureOrigin) -> [LoggedFood] {
        parsed.compactMap { piece in
            guard let food = piece.food else { return nil }
            return LoggedFood(food: food, amount: piece.amount ?? food.defaultAmount, amountIsEstimate: piece.amountIsEstimate, origin: origin)
        }
    }
}
