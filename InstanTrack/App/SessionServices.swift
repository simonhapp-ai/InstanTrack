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
    let workout: WorkoutService
    let sync: SyncEngine
    @ObservationIgnored let gemini: GeminiService
    @ObservationIgnored let foodLookup: FoodLookupService
    @ObservationIgnored let health: HealthDataService
    @ObservationIgnored let analytics: ProductAnalytics
    @ObservationIgnored let reminders = ReminderScheduler()

    private(set) var profile: UserProfile

    init(
        user: AuthUser,
        context: ModelContext,
        supabase: SupabaseClient?,
        configuration: AppConfiguration,
        analytics: ProductAnalytics,
        liveActivity: LiveActivityControlling,
        widgetPublisher: WidgetSnapshotPublishing,
        health: HealthDataService,
        foodLookup: FoodLookupService
    ) {
        let cloud = supabase != nil && !user.isDemo
        let store = LocalStore(context: context, userId: user.id, isSyncEnabled: cloud)
        if user.isDemo { DemoDataSeeder.seedIfNeeded(store: store) }

        let profiles = ProfileRepository(store: store)
        profiles.ensureProfile(email: user.email)
        let repository = LocalWorkoutRepository(store: store)

        self.user = user
        self.store = store
        self.workoutRepository = repository
        self.profiles = profiles
        self.nutrition = LocalNutritionRepository(store: store)
        self.analytics = analytics
        self.health = health
        self.foodLookup = foodLookup
        self.profile = profiles.profile()
        self.sync = SyncEngine(store: store, remote: cloud ? supabase.map { SupabaseSyncClient(client: $0) } : nil)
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

        store.onLocalChange = { [weak self] in self?.sync.scheduleSync() }
        sync.onRemoteChanges = { [weak self] in self?.refreshAfterRemoteChanges() }
    }

    var weightDisplay: WeightDisplay { WeightDisplay(unit: profile.units) }

    func updateProfile(_ change: (inout UserProfile) -> Void) {
        var updated = profile
        change(&updated)
        profile = profiles.save(updated)
        workout.unit = profile.units
    }

    private func refreshAfterRemoteChanges() {
        profile = profiles.profile()
        workout.unit = profile.units
        workout.reloadHistory()
        if !workout.isActive { workout.restoreActiveWorkout() }
    }
}
