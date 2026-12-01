import Foundation
import Observation
import SwiftData
import Supabase
import InstanTrackKit

enum AppTab: Hashable {
    case home, plan, understand, progress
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
    /// Shows the sign-in screen instead of the onboarding (returning users).
    var wantsSignIn = false
    var selectedTab: AppTab = .home
    var isWorkoutPresented = false
    var isStartWorkoutPresented = false
    var isProfilePresented = false
    var isNutritionPresented = false
    var isWeekProgressPresented = false
    /// Month view behind the streak badge (food + training per day).
    var isActivityCalendarPresented = false
    /// `-uiPreview nutrition-history` opens the food history directly (screenshots only).
    var opensFoodHistory = false
    /// Re-running the onboarding for an existing account (from the profile).
    var isOnboardingReplayPresented = false
    #if DEBUG
    /// `-uiPreview onboarding-<stage>` opens the quick onboarding at that stage (screenshots only).
    var onboardingPreviewStage: String?
    /// `-uiPreview understand-<front|back|upper|lower>[-<muscle>]` for body map screenshots.
    var bodyMapPreview: (viewpoint: String, muscle: String?, edit: Bool)?
    /// `-uiPreview week-adjust|plan-adapted`: the holiday scenario (Arnold split, 2× gym + calisthenics).
    var weekAdjustPreview: (text: String, scrolls: Bool)?
    #endif

    let configuration: AppConfiguration
    @ObservationIgnored let container: ModelContainer
    @ObservationIgnored let supabase: SupabaseClient?
    @ObservationIgnored private let cloudAuth: SupabaseAuthService?
    @ObservationIgnored private let localAuth: LocalAuthService
    @ObservationIgnored let analytics: ProductAnalytics
    @ObservationIgnored private let liveActivity: LiveActivityControlling
    @ObservationIgnored private let widgetPublisher: WidgetSnapshotPublishing
    @ObservationIgnored let health: HealthDataService
    @ObservationIgnored private let foodLookup: FoodLookupService
    @ObservationIgnored private var launchTask: Task<Void, Never>?
    @ObservationIgnored private let defaults: UserDefaults

    static let onboardingCompletedKey = "onboarding.completed.v2"

    init(
        configuration: AppConfiguration = .load(),
        container: ModelContainer? = nil,
        defaults: UserDefaults = .standard,
        autoLaunch: Bool = true
    ) {
        self.configuration = configuration
        self.defaults = defaults
        self.hasCompletedOnboarding = defaults.bool(forKey: Self.onboardingCompletedKey)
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
        self.localAuth = LocalAuthService(defaults: defaults)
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
        #if DEBUG
        // Screenshot/QA helper: `-uiPreview home|plan|understand|progress|profile|week|nutrition|workout|onboarding`.
        if let screen = defaults.string(forKey: "uiPreview") {
            applyPreview(screen)
            return
        }
        #endif
        if let cloudAuth, let user = await cloudAuth.restoreSession() {
            activate(user)
        } else if let user = await localAuth.restoreSession() {
            activate(user)
        } else {
            phase = .signedOut
        }
        analytics.track(.appOpened)
    }

    func signIn(email: String, password: String) async throws {
        guard let cloudAuth else { throw AuthError.notConfigured }
        let user = try await cloudAuth.signIn(email: email, password: password)
        await localAuth.signOut()
        activate(user)
    }

    func signUp(email: String, password: String) async throws -> SignUpOutcome {
        guard let cloudAuth else { throw AuthError.notConfigured }
        let outcome = try await cloudAuth.signUp(email: email, password: password)
        if case .signedIn(let user) = outcome {
            await localAuth.signOut()
            activate(user)
        }
        return outcome
    }

    /// Demo account with sample history.
    func startDemo() {
        activate(localAuth.startDemo())
    }

    /// Personal profile on this device only – no sample data, ideal for your own values.
    func startLocal() {
        activate(localAuth.startLocal())
    }

    func signOut() async {
        if let session {
            if session.workout.isActive { session.workout.discardWorkout() }
            if session.user.isLocalOnly {
                await localAuth.signOut()
            } else {
                await session.sync.syncNow()
                await cloudAuth?.signOut()
            }
        }
        widgetPublisher.publish(.inactive)
        liveActivity.end(finalState: nil)
        resetPresentation()
        phase = .signedOut
    }

    func deleteAccount() async throws {
        guard let session else { return }
        if session.user.isLocalOnly {
            session.store.eraseAllLocalData()
            UserDefaults.standard.removeObject(forKey: "\(DemoDataSeeder.seededKey).\(session.user.id)")
            try await localAuth.deleteAccount()
        } else {
            try await cloudAuth?.deleteAccount()
            session.store.eraseAllLocalData()
        }
        widgetPublisher.publish(.inactive)
        liveActivity.end(finalState: nil)
        resetPresentation()
        phase = .signedOut
    }

    private func resetPresentation() {
        isWorkoutPresented = false
        isProfilePresented = false
        isNutritionPresented = false
        isWeekProgressPresented = false
        isActivityCalendarPresented = false
        selectedTab = .home
    }

    // MARK: Onboarding

    /// Stores the answers; they're applied as soon as an account is active.
    func finishOnboarding(_ draft: OnboardingDraft) {
        draft.save(to: defaults)
        defaults.set(true, forKey: Self.onboardingCompletedKey)
        hasCompletedOnboarding = true
        applyPendingOnboarding()
    }

    /// Back from the sign-in screen to the onboarding.
    func restartOnboarding() {
        defaults.set(false, forKey: Self.onboardingCompletedKey)
        hasCompletedOnboarding = false
        wantsSignIn = false
    }

    /// Replay from the profile: applies the new answers to the current account.
    func applyReplayedOnboarding(_ draft: OnboardingDraft) {
        session?.applyOnboarding(draft)
        isOnboardingReplayPresented = false
    }

    private func applyPendingOnboarding() {
        guard let session, let draft = OnboardingDraft.load(from: defaults) else { return }
        session.applyOnboarding(draft)
        OnboardingDraft.clear(from: defaults)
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
        if !hasCompletedOnboarding {
            // Signed in without onboarding (returning user): don't force it again.
            defaults.set(true, forKey: Self.onboardingCompletedKey)
            hasCompletedOnboarding = true
        }
        applyPendingOnboarding()
        isWorkoutPresented = session.workout.isActive
        Task { await session.sync.syncNow() }
    }

    #if DEBUG
    private func applyPreview(_ screen: String) {
        if screen.hasPrefix("onboarding") {
            hasCompletedOnboarding = false
            onboardingPreviewStage = screen.split(separator: "-").dropFirst().first.map(String.init)
            phase = .signedOut
            return
        }
        activate(localAuth.startDemo())
        // A workout left over from a `-uiPreview workout` run would cover every other screen.
        if screen != "workout", let workout = session?.workout {
            for _ in 0..<10 {
                if !workout.isActive { workout.restoreActiveWorkout() }
                guard workout.isActive else { break }
                workout.discardWorkout()
            }
            isWorkoutPresented = false
        }
        switch screen {
        case "plan": selectedTab = .plan
        case "understand": selectedTab = .understand
        case let name where name.hasPrefix("understand-"):
            let parts = name.split(separator: "-").dropFirst().map(String.init)
            bodyMapPreview = (parts.first ?? "front", parts.dropFirst().first, parts.contains("edit"))
            selectedTab = .understand
        case "progress": selectedTab = .progress
        case "profile": isProfilePresented = true
        case "week": isWeekProgressPresented = true
        case "nutrition": isNutritionPresented = true
        case "nutrition-history":
            opensFoodHistory = true
            isNutritionPresented = true
        case "calendar": isActivityCalendarPresented = true
        case "week-adjust", "week-adjust-preview", "plan-adapted":
            selectedTab = .plan
            preparePlanScenario(applyHoliday: screen == "plan-adapted", scrolls: screen == "week-adjust-preview")
        case "workout": startTodaysWorkout()
        default: selectedTab = .home
        }
    }

    /// Arnold split 3× gym with upper-body focus + strength – then "Urlaub: 2× Gym, sonst Calisthenics".
    private func preparePlanScenario(applyHoliday: Bool, scrolls: Bool) {
        guard let session else { return }
        let current = session.plans.currentPlan()
        session.updateProfile { $0.subGoals = [.upperBody, .strength] }
        var plan = session.createPlan(from: PlanRequest(
            name: "Arnold-Split", location: .gym, equipment: TrainingLocation.gym.defaultEquipment, weekdays: [1, 3, 5],
            sessionMinutes: 60, experience: session.profile.experience ?? .oneToThreeYears, goal: session.profile.goalPhase,
            subGoals: [.upperBody, .strength], split: .arnold
        ), replacing: current)
        plan.setOverride(nil, forWeekOf: .now)
        plan = session.plans.save(plan)
        guard applyHoliday else {
            weekAdjustPreview = ("Nächste Woche Urlaub: nur 2× ins Gym, sonst Calisthenics. Im Park gibt es eine Klimmzugstange.", scrolls)
            return
        }
        let text = "Urlaub: nur 2× ins Gym, sonst Calisthenics. Im Park gibt es eine Klimmzugstange."
        let wish = WeekWishParser.parse(text)
        let editable = session.editableWeekdays(weekOf: .now)
        let request = session.weekRequest(plan: plan, weekOf: .now, availability: wish.availability(planWeekdays: plan.weekdays, editable: editable),
                                          bodyweightEquipment: wish.equipment, sessionMinutes: plan.sessionMinutes)
        session.saveWeek(request, result: session.adaptWeek(request), weekOf: .now, reason: wish.reason)
    }
    #endif

    // MARK: Routing

    func handle(url: URL) {
        guard url.scheme == SharedConfiguration.urlScheme else { return }
        switch url.host {
        case "workout", "start":
            if session?.workout.isActive == true {
                isWorkoutPresented = true
            } else {
                startTodaysWorkout()
            }
        default:
            break
        }
    }

    /// "LOS": today's planned workout (on a rest day the next one, like the LOS button),
    /// started in one step with everything pre-filled. Without a plan: the focus picker.
    func startTodaysWorkout() {
        guard let session else { return }
        if session.workout.isActive {
            isWorkoutPresented = true
            return
        }
        let today = TrainingPlan.weekday(of: .now)
        if let plan = session.plans.currentPlan()?.forWeek(of: .now),
           let day = plan.day(for: today) ?? plan.days.first(where: { $0.weekday > today }) ?? plan.days.first {
            session.workout.startWorkout(planned: day.workout)
            isWorkoutPresented = true
        } else {
            isStartWorkoutPresented = true
        }
    }

    func start(_ workout: PlannedWorkout) {
        guard let session else { return }
        if !session.workout.isActive { session.workout.startWorkout(planned: workout) }
        isWorkoutPresented = true
    }

    func handleQuickAction(_ action: WorkoutQuickAction) async {
        await launchTask?.value
        guard let session else { return }
        if !session.workout.isActive { session.workout.restoreActiveWorkout() }
        if action == .openWorkout {
            if session.workout.isActive { isWorkoutPresented = true } else { startTodaysWorkout() }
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
