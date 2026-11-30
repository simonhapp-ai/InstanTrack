import Foundation
import Supabase
import InstanTrackKit

enum GeminiServiceError: LocalizedError, Equatable {
    case unavailable
    case invalidResponse
    case rateLimited

    var errorDescription: String? {
        switch self {
        case .unavailable, .invalidResponse: "AI input isn't available right now."
        case .rateLimited: "AI input is busy right now. Try again in a minute."
        }
    }
}

/// Optional AI assistance. The app works fully without it.
/// The Gemini API key lives only in the Supabase Edge Function – never in the app.
@MainActor
protocol GeminiService: AnyObject {
    var isAvailable: Bool { get }
    func parseFood(_ text: String) async throws -> [FoodParseItem]
    func exerciseAlternatives(for exercise: String, situation: String, candidates: [String]) async throws -> [ExerciseAlternativeSuggestion]
}

/// Calls the `gemini-parser` Edge Function with the user's session.
@MainActor
final class SupabaseGeminiService: GeminiService {
    private let client: SupabaseClient
    private let functionName: String
    private let analytics: ProductAnalytics

    var isAvailable: Bool { true }

    init(client: SupabaseClient, functionName: String, analytics: ProductAnalytics) {
        self.client = client
        self.functionName = functionName
        self.analytics = analytics
    }

    func parseFood(_ text: String) async throws -> [FoodParseItem] {
        let data = try await invoke(GeminiParserRequest(task: .foodParse, input: Self.limit(text)))
        do {
            let items = try GeminiResponseValidator.validateFoodParse(data)
            analytics.track(.geminiSuccess, ["task": GeminiTask.foodParse.rawValue])
            return items
        } catch {
            analytics.track(.geminiFailure, ["task": GeminiTask.foodParse.rawValue, "reason": "validation"])
            throw Self.map(error)
        }
    }

    func exerciseAlternatives(for exercise: String, situation: String, candidates: [String]) async throws -> [ExerciseAlternativeSuggestion] {
        let input = Self.limit("Current exercise: \(exercise). Situation: \(situation)")
        let data = try await invoke(GeminiParserRequest(task: .exerciseAlternatives, input: input, candidates: candidates))
        do {
            let result = try GeminiResponseValidator.validateExerciseAlternatives(data, allowedNames: candidates)
            analytics.track(.geminiSuccess, ["task": GeminiTask.exerciseAlternatives.rawValue])
            return result
        } catch {
            analytics.track(.geminiFailure, ["task": GeminiTask.exerciseAlternatives.rawValue, "reason": "validation"])
            throw Self.map(error)
        }
    }

    private func invoke(_ request: GeminiParserRequest) async throws -> Data {
        analytics.track(.geminiRequest, ["task": request.task.rawValue])
        do {
            let passthrough: @Sendable (Data, HTTPURLResponse) throws -> Data = { data, _ in data }
            return try await client.functions.invoke(functionName, options: FunctionInvokeOptions(body: request), decode: passthrough)
        } catch FunctionsError.httpError(let code, let data) {
            analytics.track(.geminiFailure, ["task": request.task.rawValue, "reason": "http_\(code)"])
            // The function answers `{success:false,error:{code,...}}`; surface rate limits.
            if code == 429 || String(decoding: data, as: UTF8.self).contains("\"rate_limited\"") {
                throw GeminiServiceError.rateLimited
            }
            throw GeminiServiceError.unavailable
        } catch {
            analytics.track(.geminiFailure, ["task": request.task.rawValue, "reason": "network"])
            throw GeminiServiceError.unavailable
        }
    }

    private static func limit(_ text: String) -> String {
        String(text.trimmingCharacters(in: .whitespacesAndNewlines).prefix(GeminiParserRequest.maxInputLength))
    }

    private static func map(_ error: Error) -> GeminiServiceError {
        if case GeminiValidationError.serviceError(let code, _) = error, code == "rate_limited" { return .rateLimited }
        return .invalidResponse
    }
}

/// Used in Demo mode or when Supabase isn't configured.
@MainActor
final class UnavailableGeminiService: GeminiService {
    var isAvailable: Bool { false }
    func parseFood(_ text: String) async throws -> [FoodParseItem] { throw GeminiServiceError.unavailable }
    func exerciseAlternatives(for exercise: String, situation: String, candidates: [String]) async throws -> [ExerciseAlternativeSuggestion] {
        throw GeminiServiceError.unavailable
    }
}

#if DEBUG
/// Previews and tests only – never wired into the production flow.
@MainActor
final class MockGeminiService: GeminiService {
    var isAvailable: Bool { true }
    var foodItems: [FoodParseItem] = [
        FoodParseItem(name: "Skyr", quantity: 250, unit: .g),
        FoodParseItem(name: "Banana", quantity: 1, unit: .piece),
    ]
    var alternatives: [ExerciseAlternativeSuggestion] = []
    var shouldFail = false

    func parseFood(_ text: String) async throws -> [FoodParseItem] {
        if shouldFail { throw GeminiServiceError.unavailable }
        return foodItems
    }

    func exerciseAlternatives(for exercise: String, situation: String, candidates: [String]) async throws -> [ExerciseAlternativeSuggestion] {
        if shouldFail { throw GeminiServiceError.unavailable }
        return alternatives.filter { candidates.contains($0.exercise) }
    }
}
#endif
