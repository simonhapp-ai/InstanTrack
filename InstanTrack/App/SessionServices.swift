import Foundation
import Observation
import SwiftData
import Supabase
import InstanTrackKit

/// Everything that belongs to one signed-in user. Created on sign-in, dropped on sign-out,
/// so no data or state of another account can leak into the UI.
@MainActor
@Observable
final class SessionServices {
    let user: AuthUser
    let store: LocalStore
    let workoutRepository: LocalWorkoutRepository
    let nutrition: NutritionRepository
    let profiles: ProfileRepository
    let plans: PlanRepository
    let workout: WorkoutService
    let sync: SyncEngine
    let articles: ArticleStore
    @ObservationIgnored let gemini: GeminiService
    @ObservationIgnored let foodLookup: FoodLookupService
    @ObservationIgnored let health: HealthDataService
    @ObservationIgnored let analytics: ProductAnalytics
    @ObservationIgnored let reminders = ReminderScheduler()

    private(set) var profile: UserProfile
    private let defaults: UserDefaults

    init(
        user: AuthUser,
        context: ModelContext,
        supabase: SupabaseClient?,
        configuration: AppConfiguration,
        analytics: ProductAnalytics,
        liveActivity: LiveActivityControlling,
        widgetPublisher: WidgetSnapshotPublishing,
        health: HealthDataService,
        foodLookup: FoodLookupService,
        defaults: UserDefaults = .standard
    ) {
        let cloud = supabase != nil && !user.isLocalOnly
        let store = LocalStore(context: context, userId: user.id, isSyncEnabled: cloud)
        if user.hasSampleData { DemoDataSeeder.seedIfNeeded(store: store, defaults: defaults) }

        let profiles = ProfileRepository(store: store)
        profiles.ensureProfile(email: user.email)
        let repository = LocalWorkoutRepository(store: store)

        self.user = user
        self.store = store
        self.workoutRepository = repository
        self.profiles = profiles
        self.plans = PlanRepository(store: store)
        self.nutrition = LocalNutritionRepository(store: store)
        self.articles = ArticleStore(client: supabase)
        self.analytics = analytics
        self.health = health
        self.foodLookup = foodLookup
        self.profile = profiles.profile()
        self.defaults = defaults
        self.sync = SyncEngine(store: store, remote: cloud ? supabase.map { SupabaseSyncClient(client: $0) } : nil, defaults: defaults)
        if cloud, let supabase {
            self.gemini = SupabaseGeminiService(client: supabase, functionName: configuration.geminiFunctionName, analytics: analytics)
        } else {
            self.gemini = UnavailableGeminiService()
        }
        self.workout = WorkoutService(
            repository: repository,
            analytics: analytics,
            liveActivity: liveActivity,
            widgetPublisher: widgetPublisher
        )
        workout.unit = profile.units
        workout.profileInputs = { [weak self] in self?.strengthInputs ?? StrengthProfileInputs() }
        workout.weeklyGoal = { [weak self] in max(1, self?.plans.currentPlan()?.days.count ?? 3) }
        workout.refreshStrengthProfile()

        store.onLocalChange = { [weak self] in self?.sync.scheduleSync() }
        sync.onRemoteChanges = { [weak self] in self?.refreshAfterRemoteChanges() }
    }

    var weightDisplay: WeightDisplay { WeightDisplay(unit: profile.units) }

    var latestBodyWeight: Double? {
        profiles.bodyWeights().max { $0.measuredAt < $1.measuredAt }?.weightKg
    }

    var strengthInputs: StrengthProfileInputs {
        StrengthProfileInputs(
            benchmarks: profile.strengthBenchmarks ?? [],
            endurance: profile.endurance,
            bodyWeight: latestBodyWeight,
            sex: profile.sex,
            experience: profile.experience,
            age: profile.age()
        )
    }

    var bioAgeStore: BioAgeStore { BioAgeStore(userId: user.id, defaults: defaults) }

    func updateProfile(_ change: (inout UserProfile) -> Void) {
        var updated = profile
        change(&updated)
        profile = profiles.save(updated)
        workout.unit = profile.units
        workout.refreshStrengthProfile()
    }

    /// Days in a row with logged food (today still open doesn't break it).
    func foodStreak(now: Date = .now) -> Streak {
        let since = Calendar.current.date(byAdding: .day, value: -400, to: now) ?? now
        return StreakCalculator.dailyStreak(days: nutrition.loggedDays(since: since), today: now)
    }

    func logBodyWeight(_ kg: Double) {
        profiles.logBodyWeight(kg)
        workout.refreshStrengthProfile()
    }

    /// Applies the onboarding answers once: profile, body weight, first plan, bio-age answers.
    @discardableResult
    func applyOnboarding(_ draft: OnboardingDraft, now: Date = .now) -> TrainingPlan {
        updateProfile { profile in
            if !draft.name.trimmingCharacters(in: .whitespaces).isEmpty { profile.displayName = draft.name.trimmingCharacters(in: .whitespaces) }
            profile.birthYear = draft.birthYear
            profile.sex = draft.sex
            profile.heightCm = draft.heightCm
            profile.units = draft.units
            profile.experience = draft.experience
            if profile.goalPhase != draft.goal || profile.goalPhaseStartedAt == nil {
                profile.goalPhase = draft.goal
                profile.goalPhaseStartedAt = now
            }
            profile.goalEndDate = Calendar.current.date(byAdding: .weekOfYear, value: draft.programWeeks, to: now)
            profile.injuries = draft.injuries
            profile.subGoals = draft.subGoals
            profile.strengthBenchmarks = draft.benchmarks
            profile.endurance = draft.endurance.isEmpty ? nil : draft.endurance
            if profile.proteinTarget == nil, let weight = draft.weightKg { profile.proteinTarget = Int((weight * 1.8).rounded()) }
            profile.onboardingCompletedAt = now
        }
        if let weight = draft.weightKg, abs((latestBodyWeight ?? 0) - weight) > 0.05 {
            logBodyWeight(weight)
        }
        if let answers = draft.bioAge { bioAgeStore.save(answers) }
        let plan = createPlan(from: draft.planRequest, now: now)
        analytics.track(.workoutStarted, ["mode": "onboarding_plan"])
        return plan
    }

    @discardableResult
    func createPlan(from request: PlanRequest, replacing existing: TrainingPlan? = nil, now: Date = .now) -> TrainingPlan {
        var plan = PlanGenerator.generate(request, userId: user.id, library: workout.catalog.all, usage: workout.usage, now: now)
        if let existing {
            plan = TrainingPlan(id: existing.id, userId: user.id, name: existing.name, location: plan.location,
                                equipment: plan.equipment, sessionMinutes: plan.sessionMinutes, subGoals: plan.subGoals,
                                preferredExerciseIds: plan.preferredExerciseIds, days: plan.days, isActive: true,
                                startsOn: existing.startsOn, createdAt: existing.createdAt)
        }
        return plans.save(plan)
    }

    private func refreshAfterRemoteChanges() {
        profile = profiles.profile()
        workout.unit = profile.units
        workout.reloadHistory()
        if !workout.isActive { workout.restoreActiveWorkout() }
    }
}
