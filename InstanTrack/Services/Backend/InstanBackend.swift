import Foundation
import InstanTrackKit
import Supabase

/// Runtime configuration from Info.plist (filled from Config/*.xcconfig). Only the *publishable* key – RLS protects the data.
nonisolated struct BackendConfiguration: Sendable {
    var url: URL
    var publishableKey: String

    static func load(from bundle: Bundle = .main) -> BackendConfiguration? {
        func string(_ key: String) -> String? {
            guard let value = (bundle.object(forInfoDictionaryKey: key) as? String)?.trimmingCharacters(in: .whitespaces),
                  !value.isEmpty, !value.hasPrefix("$(") else { return nil }
            return value
        }
        guard let url = string("SupabaseURL").flatMap(URL.init(string:)), url.host != nil,
              let key = string("SupabasePublishableKey"), !key.hasPrefix("sb_secret_") else { return nil }
        return BackendConfiguration(url: url, publishableKey: key)
    }
}

/// The signed-in Instan account (shared with InstanTrain) and its InstanTrack profile.
nonisolated struct Account: Codable, Hashable, Sendable {
    var userID: UUID
    var email: String?
    var displayName: String
    var friendCode: String?
}

nonisolated struct RemoteFriend: Decodable, Hashable, Sendable {
    var id: UUID
    var displayName: String
    var since: Date

    enum CodingKeys: String, CodingKey {
        case id, since
        case displayName = "display_name"
    }
}

enum BackendError: LocalizedError, Equatable {
    case notSignedIn
    case friendCodeNotFound
    case ownCode
    /// No photo scans left today (this account or everyone).
    case dailyLimit
    case message(String)

    var errorDescription: String? {
        switch self {
        case .notSignedIn: "Melde dich zuerst an."
        case .friendCodeNotFound: "Diesen Code gibt es nicht. Prüf ihn noch einmal."
        case .ownCode: "Das ist dein eigener Code."
        case .dailyLimit: "Für heute ist die genaue Foto-Erkennung aufgebraucht."
        case .message(let text): text
        }
    }
}

/// Everything InstanTrack does on the server: the Instan account, friends and the message delivery queue.
/// Tables live in the schema `track` of the InstanTrain project (migrations in the InstanTrain repo).
@MainActor
protocol SocialBackend: AnyObject {
    func restoreSession() async -> (id: UUID, email: String?)?
    func signInWithApple(idToken: String, nonce: String, fullName: String?) async throws -> (id: UUID, email: String?, name: String?)
    func signInWithGoogle() async throws -> (id: UUID, email: String?, name: String?)
    func signIn(email: String, password: String) async throws -> (id: UUID, email: String?)
    /// nil = the e-mail must be confirmed first.
    func signUp(email: String, password: String) async throws -> (id: UUID, email: String?)?
    func handle(url: URL) async -> (id: UUID, email: String?)?
    func signOut() async
    func deleteAccount() async throws

    /// Creates the InstanTrack profile on first use, returns name + friend code.
    func ensureProfile(userID: UUID, name: String) async throws -> (name: String, code: String)
    func rename(userID: UUID, to name: String) async throws
    func friends() async throws -> [RemoteFriend]
    func addFriend(code: String) async throws -> RemoteFriend
    func removeFriend(_ id: UUID, me: UUID) async throws
    /// Ends the friendship and blocks friend codes both ways (App Store guideline 1.2).
    func block(_ id: UUID) async throws

    func send(_ message: WireMessage, photo: Data?) async throws
    /// Messages waiting for me, oldest first.
    func inbox(me: UUID) async throws -> [WireMessage]
    func downloadPhoto(path: String) async throws -> Data
    /// Delivered: delete the photo and the row on the server.
    func acknowledge(_ message: WireMessage) async throws
    /// My messages nobody fetched within 7 days: delete them and their photos.
    func cleanUpExpired(me: UUID) async throws

    /// What is on a food photo (≤ 380 KB JPEG without metadata). Only with the user's consent; the server keeps nothing.
    func recognizeFood(jpeg: Data) async throws -> [RecognizedFood]
}

@MainActor
final class SupabaseSocialBackend: SocialBackend {
    static let redirectURL = URL(string: "instantrack://auth-callback")!
    private static let bucket = "track-chat"
    private let client: SupabaseClient

    init(configuration: BackendConfiguration) {
        client = SupabaseClient(supabaseURL: configuration.url, supabaseKey: configuration.publishableKey,
                                options: SupabaseClientOptions(auth: .init(redirectToURL: Self.redirectURL,
                                                                           emitLocalSessionAsInitialSession: true)))
    }

    private var track: PostgrestClient { client.schema("track") }

    // MARK: Account

    func restoreSession() async -> (id: UUID, email: String?)? {
        // `client.auth.session` refreshes an expired access token; nil = never signed in or signed out.
        guard let session = try? await client.auth.session else { return nil }
        return (session.user.id, session.user.email)
    }

    func signInWithApple(idToken: String, nonce: String, fullName: String?) async throws -> (id: UUID, email: String?, name: String?) {
        do {
            let session = try await client.auth.signInWithIdToken(credentials: OpenIDConnectCredentials(provider: .apple, idToken: idToken, nonce: nonce))
            if let fullName, !fullName.isEmpty {
                _ = try? await client.auth.update(user: UserAttributes(data: ["full_name": .string(fullName)]))
            }
            return (session.user.id, session.user.email, fullName ?? Self.name(of: session.user))
        } catch {
            throw BackendError.message(Self.friendly(error))
        }
    }

    func signInWithGoogle() async throws -> (id: UUID, email: String?, name: String?) {
        do {
            let session = try await client.auth.signInWithOAuth(provider: .google, redirectTo: Self.redirectURL)
            return (session.user.id, session.user.email, Self.name(of: session.user))
        } catch {
            if Self.isCancellation(error) { throw CancellationError() }
            throw BackendError.message(Self.friendly(error))
        }
    }

    func signIn(email: String, password: String) async throws -> (id: UUID, email: String?) {
        do {
            let session = try await client.auth.signIn(email: email.trimmingCharacters(in: .whitespaces), password: password)
            return (session.user.id, session.user.email)
        } catch {
            throw BackendError.message(Self.friendly(error))
        }
    }

    func signUp(email: String, password: String) async throws -> (id: UUID, email: String?)? {
        do {
            let response = try await client.auth.signUp(email: email.trimmingCharacters(in: .whitespaces), password: password,
                                                        redirectTo: Self.redirectURL)
            return response.session.map { ($0.user.id, $0.user.email) }
        } catch {
            throw BackendError.message(Self.friendly(error))
        }
    }

    func handle(url: URL) async -> (id: UUID, email: String?)? {
        guard url.host == Self.redirectURL.host, let session = try? await client.auth.session(from: url) else { return nil }
        return (session.user.id, session.user.email)
    }

    func signOut() async {
        try? await client.auth.signOut(scope: .local)
    }

    func deleteAccount() async throws {
        do {
            // Photos are not deleted by the cascade – remove mine that still wait for someone.
            if let me = try? await client.auth.session.user.id {
                let pending: [PhotoRow] = (try? await track.from("messages").select("photo_path").eq("sender_id", value: me)
                    .not("photo_path", operator: .is, value: "null").execute().value) ?? []
                let paths = pending.compactMap(\.photoPath)
                if !paths.isEmpty { _ = try? await client.storage.from(Self.bucket).remove(paths: paths) }
            }
            try await client.rpc("delete_my_account").execute()
            try? await client.auth.signOut(scope: .local)
        } catch {
            throw BackendError.message("Dein Konto konnte gerade nicht gelöscht werden. Versuch es noch einmal, wenn du online bist.")
        }
    }

    // MARK: Profile & friends

    private nonisolated struct ProfileRow: Codable {
        var id: UUID
        var displayName: String
        var friendCode: String?
        enum CodingKeys: String, CodingKey {
            case id
            case displayName = "display_name"
            case friendCode = "friend_code"
        }
    }

    private nonisolated struct PhotoRow: Decodable {
        var photoPath: String?
        enum CodingKeys: String, CodingKey { case photoPath = "photo_path" }
    }

    func ensureProfile(userID: UUID, name: String) async throws -> (name: String, code: String) {
        let existing: [ProfileRow] = try await track.from("profiles").select("id, display_name, friend_code").eq("id", value: userID)
            .execute().value
        if let row = existing.first, let code = row.friendCode { return (row.displayName, code) }
        let created: ProfileRow = try await track.from("profiles")
            .insert(ProfileInsert(id: userID, display_name: Self.clean(name)), returning: .representation)
            .select("id, display_name, friend_code").single().execute().value
        return (created.displayName, created.friendCode ?? "")
    }

    func rename(userID: UUID, to name: String) async throws {
        nonisolated struct Rename: Encodable {
            var display_name: String
            var updated_at: Date
        }
        try await track.from("profiles").update(Rename(display_name: Self.clean(name), updated_at: Date())).eq("id", value: userID).execute()
    }

    func friends() async throws -> [RemoteFriend] {
        try await track.rpc("my_friends").execute().value
    }

    func addFriend(code: String) async throws -> RemoteFriend {
        do {
            let rows: [RemoteFriend] = try await track.rpc("add_friend", params: ["code": code]).execute().value
            guard let friend = rows.first else { throw BackendError.friendCodeNotFound }
            return friend
        } catch let error as BackendError {
            throw error
        } catch {
            let text = String(describing: error).lowercased()
            if text.contains("friend code not found") { throw BackendError.friendCodeNotFound }
            if text.contains("your own code") { throw BackendError.ownCode }
            throw BackendError.message(Self.friendly(error))
        }
    }

    func removeFriend(_ id: UUID, me: UUID) async throws {
        let (a, b) = me.uuidString.lowercased() < id.uuidString.lowercased() ? (me, id) : (id, me)
        try await track.from("friendships").delete().eq("user_a", value: a).eq("user_b", value: b).execute()
    }

    func block(_ id: UUID) async throws {
        try await track.rpc("block_user", params: ["other": id]).execute()
    }

    // MARK: Messages

    func send(_ message: WireMessage, photo: Data?) async throws {
        if let path = message.photoPath, let photo {
            try await client.storage.from(Self.bucket).upload(path, data: photo,
                                                              options: FileOptions(cacheControl: "3600", contentType: "image/jpeg", upsert: true))
        }
        // Retries of the same outbox item are ignored (ON CONFLICT DO NOTHING).
        try await track.from("messages").upsert(message, onConflict: "id", returning: .minimal, ignoreDuplicates: true).execute()
    }

    func inbox(me: UUID) async throws -> [WireMessage] {
        try await track.from("messages").select("id, sender_id, recipient_id, kind, body, photo_path, sent_at")
            .eq("recipient_id", value: me).order("sent_at").limit(200).execute().value
    }

    func downloadPhoto(path: String) async throws -> Data {
        try await client.storage.from(Self.bucket).download(path: path)
    }

    func acknowledge(_ message: WireMessage) async throws {
        if let path = message.photoPath { _ = try? await client.storage.from(Self.bucket).remove(paths: [path]) }
        try await track.from("messages").delete().eq("id", value: message.id).execute()
    }

    func cleanUpExpired(me: UUID) async throws {
        let expired: [PhotoRowWithID] = try await track.from("messages").select("id, photo_path").eq("sender_id", value: me)
            .lt("expires_at", value: Date()).execute().value
        guard !expired.isEmpty else { return }
        let paths = expired.compactMap(\.photoPath)
        if !paths.isEmpty { _ = try? await client.storage.from(Self.bucket).remove(paths: paths) }
        try await track.from("messages").delete().in("id", values: expired.map(\.id)).execute()
    }

    private nonisolated struct PhotoRowWithID: Decodable {
        var id: UUID
        var photoPath: String?
        enum CodingKeys: String, CodingKey {
            case id
            case photoPath = "photo_path"
        }
    }

    // MARK: Photo recognition

    func recognizeFood(jpeg: Data) async throws -> [RecognizedFood] {
        do {
            let answer: FoodPhotoAnswer = try await client.functions.invoke(
                "food-photo", options: FunctionInvokeOptions(body: ["image": jpeg.base64EncodedString()], timeoutInterval: 22))
            return answer.foods.map(\.recognized)
        } catch FunctionsError.httpError(let code, _) where code == 429 {
            throw BackendError.dailyLimit
        }
    }

    // MARK: Helpers

    static func clean(_ name: String) -> String {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? "Instan-Freund:in" : String(trimmed.prefix(40))
    }

    private static func name(of user: User) -> String? {
        let metadata = user.userMetadata
        return (metadata["full_name"] ?? metadata["name"])?.stringValue
    }

    private static func isCancellation(_ error: Error) -> Bool {
        if error is CancellationError { return true }
        let text = String(describing: error).lowercased()
        return text.contains("canceledlogin") || text.contains("cancelled") || text.contains("canceled")
    }

    /// Calm, non-technical messages. Never echoes credentials.
    static func friendly(_ error: Error) -> String {
        let text = String(describing: error).lowercased()
        if text.contains("invalid login") || text.contains("invalid_credentials") { return "E-Mail oder Passwort ist falsch." }
        if text.contains("already registered") || text.contains("user_already_exists") {
            return "Mit dieser E-Mail gibt es schon ein Instan-Konto. Melde dich an."
        }
        if text.contains("email not confirmed") || text.contains("email_not_confirmed") {
            return "Bitte bestätige zuerst deine E-Mail – schau in dein Postfach."
        }
        if text.contains("provider is not enabled") || text.contains("provider_disabled") || text.contains("unsupported provider") {
            return "Diese Anmeldung ist auf dem Server noch nicht eingerichtet."
        }
        if text.contains("pgrst106") || text.contains("invalid schema") {
            return "Freunde sind auf dem Server noch nicht freigeschaltet."
        }
        if error is URLError || text.contains("offline") || text.contains("network") { return "Du bist offline. Versuch es gleich noch einmal." }
        return "Etwas ist schiefgelaufen. Bitte versuch es noch einmal."
    }
}

/// Only the columns the client may insert (the friend code comes from the server).
private nonisolated struct ProfileInsert: Encodable {
    var id: UUID
    var display_name: String
}

/// Answer of the edge function `food-photo` (nutrients per 100 g, null when the model was not sure).
nonisolated struct FoodPhotoAnswer: Decodable, Sendable {
    struct Food: Decodable, Sendable {
        var name: String
        var grams: Double
        var kcal: Double?
        var protein: Double?
        var carbs: Double?
        var fat: Double?
        var min: Double?
        var max: Double?
        var sure: Bool?

        var recognized: RecognizedFood {
            RecognizedFood(name: name, grams: grams, kcalPer100: kcal, proteinPer100: protein, carbsPer100: carbs, fatPer100: fat,
                           low: min, high: max, isSure: sure ?? true)
        }
    }

    var foods: [Food]
}
