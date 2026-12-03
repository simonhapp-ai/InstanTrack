import Foundation

/// Runtime configuration read from Info.plist (filled from Config/*.xcconfig).
/// No secrets live here: the Supabase *publishable* key is designed to be public,
/// row level security protects the data. The Gemini key only exists server-side.
struct AppConfiguration: Sendable {
    var appName: String
    var supabaseURL: URL?
    var supabasePublishableKey: String?
    var appGroupIdentifier: String?
    var geminiFunctionName: String
    var openFoodFacts: OpenFoodFactsConfiguration

    /// Cloud features (auth, sync, AI) are available only with a configured project.
    var isSupabaseConfigured: Bool { supabaseURL != nil && supabasePublishableKey != nil }

    static func load(from bundle: Bundle = .main) -> AppConfiguration {
        func string(_ key: String) -> String? {
            guard let value = bundle.object(forInfoDictionaryKey: key) as? String else { return nil }
            let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty || trimmed.hasPrefix("$(") ? nil : trimmed
        }
        let url = string("SupabaseURL").flatMap(URL.init(string:)).flatMap { $0.host == nil ? nil : $0 }
        var key = string("SupabasePublishableKey")
        // Defensive: refuse anything that looks like a secret key in the client.
        if let candidate = key, candidate.hasPrefix("sb_secret_") {
            AppLog.app.fault("A secret key was configured for the app. It is ignored – use the publishable key.")
            key = nil
        }
        return AppConfiguration(
            appName: string("CFBundleDisplayName") ?? string("CFBundleName") ?? "InstanTrack",
            supabaseURL: url,
            supabasePublishableKey: key,
            appGroupIdentifier: string("AppGroupIdentifier"),
            geminiFunctionName: "gemini-parser",
            openFoodFacts: .default
        )
    }

    static let preview = AppConfiguration(
        appName: "InstanTrack", supabaseURL: nil, supabasePublishableKey: nil, appGroupIdentifier: nil,
        geminiFunctionName: "gemini-parser", openFoodFacts: .default
    )
}

nonisolated struct OpenFoodFactsConfiguration: Sendable {
    var baseURL: URL
    var searchURL: URL
    /// Open Food Facts asks clients to identify themselves. Generic on purpose: no personal data.
    var userAgent: String
    var timeout: TimeInterval
    var maxRetries: Int

    static let `default` = OpenFoodFactsConfiguration(
        baseURL: URL(string: "https://world.openfoodfacts.org/api/v2")!,
        // The new Open Food Facts search ("search-a-licious"); the old cgi/search.pl answers 503.
        searchURL: URL(string: "https://search.openfoodfacts.org/search")!,
        userAgent: "InstanTrack-iOS/0.1",
        timeout: 10,
        maxRetries: 1
    )
}
