import Foundation
import Supabase

struct AuthUser: Equatable, Sendable {
    var id: UUID
    var email: String?
    var isDemo: Bool
}

enum SignUpOutcome: Equatable, Sendable {
    case signedIn(AuthUser)
    /// Supabase requires e-mail confirmation before the first sign-in.
    case confirmationRequired
}

enum AuthError: LocalizedError, Equatable {
    case notConfigured
    case invalidInput(String)
    case failed(String)

    var errorDescription: String? {
        switch self {
        case .notConfigured: "Accounts aren't set up in this build. You can use Demo mode."
        case .invalidInput(let message): message
        case .failed(let message): message
        }
    }
}

@MainActor
protocol AuthService: AnyObject {
    var isCloudAvailable: Bool { get }
    /// Restores a persisted session (refreshing it if needed).
    func restoreSession() async -> AuthUser?
    func signIn(email: String, password: String) async throws -> AuthUser
    func signUp(email: String, password: String) async throws -> SignUpOutcome
    func signOut() async
    /// Deletes the account server-side (cascades to all user rows).
    func deleteAccount() async throws
    /// A fresh access token for the current user, if any.
    func accessToken() async -> String?
}

/// E-mail + password auth via Supabase. Sessions are persisted in the Keychain by the SDK.
@MainActor
final class SupabaseAuthService: AuthService {
    private let client: SupabaseClient
    var isCloudAvailable: Bool { true }

    init(client: SupabaseClient) {
        self.client = client
    }

    func restoreSession() async -> AuthUser? {
        do {
            let session = try await client.auth.session
            return AuthUser(id: session.user.id, email: session.user.email, isDemo: false)
        } catch {
            return nil
        }
    }

    func signIn(email: String, password: String) async throws -> AuthUser {
        try Self.validate(email: email, password: password)
        do {
            let session = try await client.auth.signIn(email: email.trimmingCharacters(in: .whitespaces), password: password)
            return AuthUser(id: session.user.id, email: session.user.email, isDemo: false)
        } catch {
            AppLog.auth.notice("Sign in failed")
            throw AuthError.failed(Self.friendlyMessage(for: error))
        }
    }

    func signUp(email: String, password: String) async throws -> SignUpOutcome {
        try Self.validate(email: email, password: password)
        do {
            let response = try await client.auth.signUp(email: email.trimmingCharacters(in: .whitespaces), password: password)
            if let session = response.session {
                return .signedIn(AuthUser(id: session.user.id, email: session.user.email, isDemo: false))
            }
            return .confirmationRequired
        } catch {
            AppLog.auth.notice("Sign up failed")
            throw AuthError.failed(Self.friendlyMessage(for: error))
        }
    }

    func signOut() async {
        do {
            try await client.auth.signOut(scope: .local)
        } catch {
            AppLog.auth.notice("Sign out request failed; local session cleared anyway")
        }
    }

    func deleteAccount() async throws {
        do {
            try await client.rpc("delete_my_account").execute()
            try? await client.auth.signOut(scope: .local)
        } catch {
            throw AuthError.failed("Your account couldn't be deleted right now. Please try again when you're online.")
        }
    }

    func accessToken() async -> String? {
        try? await client.auth.session.accessToken
    }

    static func validate(email: String, password: String) throws {
        let trimmed = email.trimmingCharacters(in: .whitespaces)
        guard trimmed.contains("@"), trimmed.contains("."), trimmed.count >= 5 else {
            throw AuthError.invalidInput("Please enter a valid e-mail address.")
        }
        guard password.count >= 8 else {
            throw AuthError.invalidInput("Passwords need at least 8 characters.")
        }
    }

    /// Maps SDK errors to calm, non-technical messages. Never echoes credentials.
    private static func friendlyMessage(for error: Error) -> String {
        let text = String(describing: error).lowercased()
        if text.contains("invalid login") || text.contains("invalid_credentials") {
            return "E-mail or password is incorrect."
        }
        if text.contains("already registered") || text.contains("user_already_exists") {
            return "An account with this e-mail already exists. Try signing in."
        }
        if text.contains("email not confirmed") || text.contains("email_not_confirmed") {
            return "Please confirm your e-mail first – check your inbox."
        }
        if error is URLError || text.contains("offline") || text.contains("network") {
            return "You're offline. Connect to the internet to sign in, or continue in Demo mode."
        }
        return "Something went wrong. Please try again."
    }
}

/// Local-only demo account. Data never leaves the device.
@MainActor
final class DemoAuthService: AuthService {
    static let demoUserId = UUID(uuidString: "D3300000-0000-4000-8000-000000000001")!
    private static let activeKey = "demo.session.active"
    private let defaults: UserDefaults

    var isCloudAvailable: Bool { false }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    var demoUser: AuthUser { AuthUser(id: Self.demoUserId, email: nil, isDemo: true) }

    func restoreSession() async -> AuthUser? {
        defaults.bool(forKey: Self.activeKey) ? demoUser : nil
    }

    func startDemo() -> AuthUser {
        defaults.set(true, forKey: Self.activeKey)
        return demoUser
    }

    func signIn(email: String, password: String) async throws -> AuthUser { throw AuthError.notConfigured }
    func signUp(email: String, password: String) async throws -> SignUpOutcome { throw AuthError.notConfigured }

    func signOut() async {
        defaults.set(false, forKey: Self.activeKey)
    }

    func deleteAccount() async throws {
        defaults.set(false, forKey: Self.activeKey)
    }

    func accessToken() async -> String? { nil }
}
