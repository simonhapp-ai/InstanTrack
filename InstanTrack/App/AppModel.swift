import Foundation
import Observation
import SwiftData
import Supabase
import InstanTrackKit

enum AppTab: Hashable {
    case home, history, progress, nutrition, settings
}

/// App-wide state: configuration, auth phase and simple routing.
@MainActor
@Observable
final class AppModel {
    enum Phase {
        case launching
        case signedOut
        case signedIn(SessionServices)
    }

    private(set) var phase: Phase = .launching
    private(set) var hasCompletedOnboarding: Bool
    var selectedTab: AppTab = .home
    var isWorkoutPresented = false
    var isStartWorkoutPresented = false

    let configuration: AppConfiguration
    @ObservationIgnored let container: ModelContainer
    @ObservationIgnored let supabase: SupabaseClient?
    @ObservationIgnored private let cloudAuth: SupabaseAuthService?
    @ObservationIgnored private let demoAuth: DemoAuthService
    @ObservationIgnored let analytics: ProductAnalytics
    @ObservationIgnored private let liveActivity: LiveActivityControlling
    @ObservationIgnored private let widgetPublisher: WidgetSnapshotPublishing
    @ObservationIgnored private let health: HealthDataService
    @ObservationIgnored private let foodLookup: FoodLookupService
    @ObservationIgnored private var launchTask: Task<Void, Never>?
    @ObservationIgnored private let defaults: UserDefaults

    init(
        configuration: AppConfiguration = .load(),
        container: ModelContainer? = nil,
        defaults: UserDefaults = .standard,
        autoLaunch: Bool = true
    ) {
        self.configuration = configuration
        self.defaults = defaults
        self.hasCompletedOnboarding = defaults.bool(forKey: OnboardingPreferences.completedKey)
        if let container {
            self.container = container
        } else {
            do {
                self.container = try PersistenceController.makeContainer()
            } catch {
                AppLog.persistence.fault("Persistent store unavailable, using memory: \(error.localizedDescription, privacy: .public)")
                self.container = try! PersistenceController.makeContainer(inMemory: true)
            }
        }
        if let url = configuration.supabaseURL, let key = configuration.supabasePublishableKey {
            let client = SupabaseClient(supabaseURL: url, supabaseKey: key)
            self.supabase = client
            self.cloudAuth = SupabaseAuthService(client: client)
        } else {
            self.supabase = nil
            self.cloudAuth = nil
        }
        self.demoAuth = DemoAuthService(defaults: defaults)
        let analytics = LocalProductAnalytics()
        self.analytics = analytics
        self.liveActivity = LiveActivityController(analytics: analytics)
        self.widgetPublisher = WidgetSnapshotPublisher()
        self.health = HealthKitService(defaults: defaults)
        self.foodLookup = OpenFoodFactsClient(configuration: configuration.openFoodFacts)

        // Live Activity / widget buttons run App Intents in this process and land here.
        WorkoutIntentBridge.handler = { [weak self] action in
            await self?.handleQuickAction(action)
        }
        if autoLaunch {
            launchTask = Task { [weak self] in await self?.launch() }
        }
    }

    var session: SessionServices? {
        if case .signedIn(let session) = phase { return session }
        return nil
    }

    var isCloudAvailable: Bool { cloudAuth != nil }

    // MARK: Auth

    func launch() async {
        if let cloudAuth, let user = await cloudAuth.restoreSession() {
            activate(user)
        } else if let user = await demoAuth.restoreSession() {
            activate(user)
        } else {
            phase = .signedOut
        }
        analytics.track(.appOpened)
    }

    func signIn(email: String, password: String) async throws {
        guard let cloudAuth else { throw AuthError.notConfigured }
        let user = try await cloudAuth.signIn(email: email, password: password)
        await demoAuth.signOut()
        activate(user)
    }

    func signUp(email: String, password: String) async throws -> SignUpOutcome {
        guard let cloudAuth else { throw AuthError.notConfigured }
        let outcome = try await cloudAuth.signUp(email: email, password: password)
        if case .signedIn(let user) = outcome {
            await demoAuth.signOut()
            activate(user)
            applyOnboardingPreferences()
        }
        return outcome
    }

    func startDemo() {
        activate(demoAuth.startDemo())
        applyOnboardingPreferences()
    }

    // MARK: Onboarding

    func completeOnboarding(_ preferences: OnboardingPreferences) {
        preferences.save(to: defaults)
        defaults.set(true, forKey: OnboardingPreferences.completedKey)
        hasCompletedOnboarding = true
    }

    /// Applies the onboarding choices once to a freshly created profile (new account or demo).
    private func applyOnboardingPreferences() {
        guard let session, hasCompletedOnboarding else { return }
        let key = "onboarding.applied.\(session.user.id)"
        guard !defaults.bool(forKey: key) else { return }
        let preferences = OnboardingPreferences.load(from: defaults)
        session.updateProfile { profile in
            profile.units = preferences.units
            if profile.goalPhase != preferences.goal {
                profile.goalPhase = preferences.goal
                profile.goalPhaseStartedAt = .now
            }
        }
        defaults.set(true, forKey: key)
    }

    func signOut() async {
        if let session {
            if session.workout.isActive { session.workout.discardWorkout() }
            if session.user.isDemo {
                await demoAuth.signOut()
            } else {
                await session.sync.syncNow()
                await cloudAuth?.signOut()
            }
        }
        widgetPublisher.publish(.inactive)
        liveActivity.end(finalState: nil)
        isWorkoutPresented = false
        selectedTab = .home
        phase = .signedOut
    }

    func deleteAccount() async throws {
        guard let session else { return }
        if session.user.isDemo {
            session.store.eraseAllLocalData()
            UserDefaults.standard.removeObject(forKey: "\(DemoDataSeeder.seededKey).\(session.user.id)")
            try await demoAuth.deleteAccount()
        } else {
            try await cloudAuth?.deleteAccount()
            session.store.eraseAllLocalData()
        }
        widgetPublisher.publish(.inactive)
        liveActivity.end(finalState: nil)
        phase = .signedOut
    }

    private func activate(_ user: AuthUser) {
        let session = SessionServices(
            user: user,
            context: container.mainContext,
            supabase: supabase,
            configuration: configuration,
            analytics: analytics,
            liveActivity: liveActivity,
            widgetPublisher: widgetPublisher,
            health: health,
            foodLookup: foodLookup
        )
        phase = .signedIn(session)
        isWorkoutPresented = session.workout.isActive
        Task { await session.sync.syncNow() }
    }

    // MARK: Routing

    func handle(url: URL) {
        guard url.scheme == SharedConfiguration.urlScheme else { return }
        switch url.host {
        case "workout":
            if session?.workout.isActive == true {
                isWorkoutPresented = true
            } else {
                isStartWorkoutPresented = true
            }
        case "start":
            if session?.workout.isActive == true {
                isWorkoutPresented = true
            } else {
                isStartWorkoutPresented = true
            }
        default:
            break
        }
    }

    func handleQuickAction(_ action: WorkoutQuickAction) async {
        await launchTask?.value
        guard let session else { return }
        if !session.workout.isActive { session.workout.restoreActiveWorkout() }
        if action == .openWorkout {
            if session.workout.isActive { isWorkoutPresented = true } else { isStartWorkoutPresented = true }
            return
        }
        session.workout.handle(action)
    }

    func sceneBecameActive() {
        guard let session else { return }
        if !session.workout.isActive { session.workout.restoreActiveWorkout() }
        session.sync.scheduleSync(after: .milliseconds(300))
    }
}
