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
    let energy: EnergyService
    @ObservationIgnored let gemini: GeminiService
    @ObservationIgnored let foodLookup: FoodLookupService
    @ObservationIgnored let health: HealthDataService
    @ObservationIgnored let analytics: ProductAnalytics
    @ObservationIgnored let reminders = ReminderScheduler()

    private(set) var profile: UserProfile
    @ObservationIgnored let defaults: UserDefaults
    /// Bumped when a first step (article, muscle) is marked done.
    var firstStepsRevision = 0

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
        if user.hasSampleData {
            DemoDataSeeder.seedIfNeeded(store: store, defaults: defaults)
            DemoDataSeeder.seedFoodHistoryIfNeeded(store: store, defaults: defaults)
        }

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
        self.energy = EnergyService(userId: user.id, defaults: defaults)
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
        workout.weeklyGoal = { [weak self] in max(1, self?.plans.currentPlan()?.days(forWeekOf: .now).count ?? 3) }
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

    /// Today's (or any day's) calorie + macro goal: desired weight, steps and training.
    func energyGoal(on day: Date = .now) -> EnergyService.Goal {
        energy.goal(on: day, profile: profile, bodyWeight: latestBodyWeight, trainingMinutes: trainingMinutes(on: day))
    }

    /// Minutes of finished workouts on that day (counts towards the calorie goal).
    func trainingMinutes(on day: Date) -> Double {
        let _ = store.revision
        let calendar = Calendar.current
        let workouts = workoutRepository.completedWorkouts().filter { calendar.isDate($0.startedAt, inSameDayAs: day) }
        let activities = workoutRepository.sportActivities().filter { calendar.isDate($0.startedAt, inSameDayAs: day) }
        return EnergyService.trainingMinutesByDay(workouts, activities: activities, calendar: calendar)[calendar.startOfDay(for: day)] ?? 0
    }

    /// The month view behind the streak badge: orange = food, blue = training.
    func activityCalendar(month: Date, now: Date = .now) -> [CalendarDay] {
        let calendar = Calendar.current
        guard let interval = calendar.dateInterval(of: .month, for: month) else { return [] }
        let workouts = workoutRepository.completedWorkouts().filter { $0.startedAt >= interval.start && $0.startedAt < interval.end }
        let activities = workoutRepository.sportActivities().filter { $0.startedAt >= interval.start && $0.startedAt < interval.end }
        let minutes = EnergyService.trainingMinutesByDay(workouts, activities: activities, calendar: calendar)
        let plan = plans.currentPlan()
        let food = nutrition.daySummaries(since: interval.start)
        let weight = latestBodyWeight
        let profile = profile
        return ActivityCalendar.build(
            month: month, food: food,
            target: { day in Double(self.energy.goal(on: day, profile: profile, bodyWeight: weight, trainingMinutes: minutes[day] ?? 0).calories) },
            trainedDays: Set(minutes.keys), isPlanned: { day in plan?.day(on: day, calendar: calendar) != nil },
            today: now, calendar: calendar
        )
    }

    // MARK: Adapted weeks (holiday, travel, little time) – the goals stay

    /// Weekdays of the week of `date` that already have a finished workout.
    func trainedWeekdays(weekOf date: Date = .now) -> Set<Int> {
        let calendar = Calendar.current
        let start = TrainingPlan.weekStart(of: date, calendar: calendar)
        guard let end = calendar.date(byAdding: .day, value: 7, to: start) else { return [] }
        let dates = workoutRepository.completedWorkouts().map(\.startedAt)
            + workoutRepository.sportActivities().filter { $0.deletedAt == nil }.map(\.startedAt)
        return Set(dates.filter { $0 >= start && $0 < end }.map { TrainingPlan.weekday(of: $0, calendar: calendar) })
    }

    /// Days that can still be changed: from today on (this week), or the whole week ahead.
    func editableWeekdays(weekOf date: Date, now: Date = .now) -> [Int] {
        let calendar = Calendar.current
        guard calendar.isDate(TrainingPlan.weekStart(of: date), inSameDayAs: TrainingPlan.weekStart(of: now)) else { return Array(1...7) }
        let today = TrainingPlan.weekday(of: now, calendar: calendar)
        let trained = trainedWeekdays(weekOf: now)
        return (today...7).filter { !trained.contains($0) }
    }

    /// The goals that decide the priorities of an adapted week (plan + profile, never changed).
    func weekGoals(for plan: TrainingPlan) -> [SubGoal] {
        var goals = plan.subGoals
        for goal in profile.subGoals ?? [] where !goals.contains(goal) { goals.append(goal) }
        return goals
    }

    func weekRequest(plan: TrainingPlan, weekOf date: Date, availability: [DayAvailability],
                     bodyweightEquipment: Set<AvailableEquipment>, sessionMinutes: Int, now: Date = .now) -> WeekPlanner.Request {
        let thisWeek = Calendar.current.isDate(TrainingPlan.weekStart(of: date), inSameDayAs: TrainingPlan.weekStart(of: now))
        return WeekPlanner.Request(
            plan: plan, availability: availability, bodyweightEquipment: bodyweightEquipment, sessionMinutes: sessionMinutes,
            experience: profile.experience ?? .underOneYear, goal: profile.goalPhase, subGoals: weekGoals(for: plan),
            injuries: profile.injuries ?? [], completedWeekdays: thisWeek ? trainedWeekdays(weekOf: now) : []
        )
    }

    func adaptWeek(_ request: WeekPlanner.Request) -> WeekPlanner.Result {
        WeekPlanner.adapt(request, library: workout.catalog.all, usage: workout.usage)
    }

    /// Saves the adapted week on the plan (synced with it).
    @discardableResult
    func saveWeek(_ request: WeekPlanner.Request, result: WeekPlanner.Result, weekOf date: Date, reason: WeekReason?,
                  now: Date = .now) -> TrainingPlan {
        var plan = request.plan
        let week = WeekPlanner.week(request, result: result, weekOf: date, reason: reason, now: now)
        plan.setOverride(week, forWeekOf: date, now: now)
        analytics.track(.planAdapted, ["reason": reason?.rawValue ?? "none"])
        return plans.save(plan)
    }

    /// Back to the normal plan for that week.
    func resetWeek(of plan: TrainingPlan, weekOf date: Date, now: Date = .now) {
        var plan = plan
        plan.setOverride(nil, forWeekOf: date, now: now)
        plans.save(plan)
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
            profile.disciplines = draft.sports
            if let target = draft.targetWeightKg { profile.targetWeightKg = target }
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
            // A new sport mix gets a fitting name ("Mein Laufplan"); otherwise the user's name stays.
            let name = existing.sports == plan.sports ? existing.name : plan.name
            plan = TrainingPlan(id: existing.id, userId: user.id, name: name, location: plan.location,
                                equipment: plan.equipment, sessionMinutes: plan.sessionMinutes, subGoals: plan.subGoals,
                                preferredExerciseIds: plan.preferredExerciseIds, days: plan.days, split: plan.split,
                                disciplines: plan.disciplines, weekOverrides: existing.weekOverrides, isActive: true,
                                startsOn: existing.startsOn, createdAt: existing.createdAt)
        }
        // The profile always knows what the user trains (one source for plan, onboarding and profile).
        if profile.disciplines != request.disciplines {
            updateProfile { $0.disciplines = request.disciplines }
        }
        return plans.save(plan)
    }

    /// The request that built `plan`, with other sports – days, time, place and goals stay.
    func request(for plan: TrainingPlan, sports: [TrainingDiscipline]? = nil) -> PlanRequest {
        let rests = Set(plan.days.flatMap { $0.workout.exercises.map(\.restSeconds) })
        let fixedRest = rests.count == 1 ? rests.first.flatMap { $0 }.flatMap { [60, 120, 180].contains($0) ? $0 : nil } : nil
        return PlanRequest(
            name: plan.name, location: plan.location, equipment: Set(plan.equipment), weekdays: plan.weekdays,
            sessionMinutes: plan.sessionMinutes, experience: profile.experience ?? .underOneYear, goal: profile.goalPhase,
            subGoals: plan.subGoals, injuries: profile.injuries ?? [], preferredExerciseIds: plan.preferredExerciseIds,
            split: plan.split ?? .automatic, restSeconds: fixedRest, disciplines: sports ?? plan.sports,
            easyPaceSecondsPerKm: profile.endurance?.easyPaceSecondsPerKm
        )
    }

    /// Rebuilds the plan for other sports (from the profile) and keeps its id and adapted weeks.
    @discardableResult
    func rebuildPlan(_ plan: TrainingPlan, sports: [TrainingDiscipline]) -> TrainingPlan {
        var request = request(for: plan, sports: sports)
        request.name = PlanRequest(location: plan.location, equipment: [], weekdays: [], sessionMinutes: 60,
                                   experience: .new, goal: .maintenance, disciplines: sports).name
        return createPlan(from: request, replacing: plan)
    }

    private func refreshAfterRemoteChanges() {
        profile = profiles.profile()
        workout.unit = profile.units
        workout.reloadHistory()
        if !workout.isActive { workout.restoreActiveWorkout() }
    }
}
