import Foundation
import Observation
import SwiftUI
import UIKit
import InstanTrackKit

enum MainTab: Hashable { case diary, capture, social }

/// The single source of truth for the app. Every mutation goes through here and is saved locally first.
@MainActor
@Observable
final class AppModel {
    private(set) var data: AppData
    /// The app always opens in the middle: the camera.
    var tab: MainTab = .capture {
        // Left without anything on the plate: the camera key of a chat and "add for yesterday" no longer count.
        didSet { if tab != .capture, draft.isEmpty { (checkInFor, chosenDay, chosenSlot) = (nil, nil, nil) } }
    }
    /// Erfassen was opened with the camera key of this chat – it is among the recipients.
    var checkInFor: UUID?
    /// Day and meal picked for the plate (nil = the suggestion, see `mealDay` and `mealSlot`).
    private(set) var chosenDay: LocalDay?
    var chosenSlot: DaySlot?
    /// Profile & goals sheet – opened from the key top right in Tagebuch and Freunde.
    var isProfilePresented = false

    // The meal being put together (first part of the flow) – shown on the review screen.
    var draft: [LoggedFood] = []
    var draftPhoto: UIImage?
    /// Short confirmation after sending ("Im Tagebuch · an Lea gesendet").
    var toast: String? {
        didSet {
            toastIsWarning = false
            toastNumber += 1
            forgetDeletedMeal()
        }
    }
    private(set) var toastIsWarning = false
    /// Counts up, so the same text twice in a row gets its full time.
    private(set) var toastNumber = 0
    /// Deleted a moment ago – "Rückgängig" is offered as long as the toast shows.
    private(set) var deletedMeal: (meal: Meal, settled: Bool?)?

    /// Server for account, friends and chat delivery (nil = not configured, previews and tests).
    @ObservationIgnored var backend: SocialBackend?
    var isSyncing = false
    @ObservationIgnored var isFlushing = false
    /// A friend code from an invite link, waiting for the add-friend sheet.
    var pendingFriendCode: String?

    /// Steps and workouts per day from Apple Health (see `AppModel+Energy`).
    var movement: [String: DayMovement] = [:]
    @ObservationIgnored let movementStore: MovementStore?
    /// Reads one day from Apple Health (nil in previews and tests).
    @ObservationIgnored var readMovement: ((Date) async -> DayMovement?)?

    /// The daily share of server photo scans is used up until then (`AppModel+PhotoAI`).
    @ObservationIgnored var serverPhotosPausedUntil = Date.distantPast

    @ObservationIgnored private let store: LocalStore
    @ObservationIgnored let calendar = Calendar.current
    @ObservationIgnored var now: () -> Date = { Date() }

    init(store: LocalStore = LocalStore(), data: AppData? = nil, backend: SocialBackend? = nil, movementStore: MovementStore? = nil) {
        self.store = store
        self.movementStore = movementStore
        self.movement = movementStore?.load() ?? [:]
        self.data = data ?? store.load()
        self.backend = backend
        backfillSentSlots()
        closeAllChats()
    }

    func mutate(_ change: (inout AppData) -> Void) {
        change(&data)
        store.save(data)
    }

    var today: LocalDay { LocalDay(now(), calendar: calendar) }
    /// The fixed base goal; what counts on a day is `goals(on:)`.
    var goals: DailyGoals { data.goals }

    // MARK: Onboarding & settings

    func finishOnboarding(profile: BodyProfile, goals: DailyGoals) {
        mutate {
            $0.profile = profile
            $0.goals = goals
            $0.onboardingDone = true
        }
    }

    func markPermissionsAsked() { mutate { $0.permissionsAsked = true } }

    /// New goals count from today: past days keep how they went.
    func update(goals: DailyGoals, profile: BodyProfile) {
        let past = loggedDays.filter { $0 < today && data.settledDays[$0.description] == nil }
        let results = past.map { ($0.description, goalMet(on: $0)) }
        mutate {
            for (key, met) in results { $0.settledDays[key] = met }
            $0.goals = goals
            $0.profile = profile
        }
    }


    // MARK: Draft (capture → review)

    func addToDraft(_ items: [LoggedFood]) {
        draft.append(contentsOf: items)
        mutate { data in
            Self.remember(items.map(\.food), in: &data)
            for item in items {
                data.recentFoodIDs.removeAll { $0 == item.food.id }
                data.recentFoodIDs.insert(item.food.id, at: 0)
            }
            data.recentFoodIDs = Array(data.recentFoodIDs.prefix(20))
        }
    }

    func updateDraft(_ item: LoggedFood) {
        guard let index = draft.firstIndex(where: { $0.id == item.id }) else { return }
        draft[index] = item
        if !item.food.isBundled { mutate { Self.remember([item.food], in: &$0) } }
    }

    /// Products and your own foods are known from now on. Your own values come first and replace the older ones.
    private static func remember(_ foods: [FoodItem], in data: inout AppData) {
        for food in foods where !food.isBundled {
            if food.source == .custom {
                data.knownFoods.removeAll { $0.id == food.id }
                data.knownFoods.insert(food, at: 0)
            } else if !data.knownFoods.contains(where: { $0.id == food.id }) {
                data.knownFoods.append(food)
            }
        }
    }

    /// Added by hand: the typed amount ("200 g Reis"), otherwise what you usually have of it, otherwise one portion (≈).
    func entry(for food: FoodItem, typed: String = "") -> LoggedFood {
        let said = FoodPhrase(typed).amount(for: food)
        return LoggedFood(food: food, amount: said ?? portionLearner.usualAmount(of: food) ?? food.defaultAmount,
                          amountIsEstimate: said == nil, origin: .search)
    }

    func removeFromDraft(_ id: UUID) { draft.removeAll { $0.id == id } }

    func discardDraft() {
        draft = []
        draftPhoto = nil
        (checkInFor, chosenDay, chosenSlot) = (nil, nil, nil)
    }

    // MARK: Which meal, which day

    /// The day the plate goes to: the picked one, otherwise today (before 4 in the morning still the evening before).
    var mealDay: LocalDay { chosenDay ?? .running(at: now(), calendar: calendar) }
    /// The meal: the picked one, otherwise a suggestion – by the time of day, for a past day the first one that is missing.
    var mealSlot: DaySlot {
        if let chosenSlot { return chosenSlot }
        if isAddingLater { return DaySlot.allCases.first { !trackedSlots(on: mealDay).contains($0) } ?? .evening }
        return DaySlot(date: now(), calendar: calendar)
    }
    /// For a day that is over: only for the diary, friends and flames have nothing to do with it.
    var isAddingLater: Bool { !mealDay.isLive(at: now(), calendar: calendar) }

    func trackedSlots(on day: LocalDay) -> Set<DaySlot> { Set(meals(on: day).map(\.slot)) }

    func chooseDay(_ day: LocalDay) { chosenDay = min(day, today) }

    /// "+" next to a meal in the diary: Erfassen opens and knows where the food belongs.
    func startMeal(_ slot: DaySlot, on day: LocalDay) {
        chooseDay(day)
        chosenSlot = slot
        tab = .capture
    }

    func forgetChosenMeal() { (chosenDay, chosenSlot) = (nil, nil) }

    /// "für heute", "für gestern", "für den 23. Dez."
    func forDay(_ day: LocalDay) -> String {
        day >= today.adding(days: -1, calendar: calendar) ? "für \(dayName(day))" : "für den \(dayName(day))"
    }

    /// "heute", "gestern", "23. Dez."
    func dayName(_ day: LocalDay) -> String {
        if day == today { return "heute" }
        if day == today.adding(days: -1, calendar: calendar) { return "gestern" }
        return day.date(calendar: calendar).formatted(.dateTime.day().month(.abbreviated).locale(Locale(identifier: "de_DE")))
    }

    /// The same short line for something that did not work.
    func warn(_ text: String) {
        toast = text
        toastIsWarning = true
    }

    /// Who is selected for the next check-in: the people of the last one that was sent, and the chat you came from; the first time
    /// that chat alone, or everybody. A meal only for the diary in between changes nothing.
    var suggestedRecipients: Set<UUID> {
        let last = data.meals.filter { !$0.sentTo.isEmpty }.max { $0.date < $1.date }?.sentTo
        let friends = Set(data.friends.map(\.id)), all = friends.union(data.groups.map(\.id))
        return (last.map(Set.init) ?? (checkInFor == nil ? friends : [])).union(checkInFor.map { [$0] } ?? []).intersection(all)
    }

    var draftNutrients: Nutrients { Nutrients.sum(draft.map(\.nutrients)) }

    /// Saves the draft as a meal (logbook) and sends the check-in to the chosen friends and groups.
    func sendDraft(to friendIDs: [UUID]) {
        guard !draft.isEmpty else { return }
        let date = now(), day = mealDay, isLater = isAddingLater
        let friendIDs = isLater ? [] : friendIDs
        let photo = draftPhoto.flatMap(PhotoStore.save)
        let meal = Meal(date: date, forDay: day == today ? nil : day, slot: mealSlot, items: draft, photoFile: photo, sentTo: friendIDs)
        let wasComplete = trackedSlots(on: day).count == DaySlot.allCases.count
        mutate {
            $0.meals.append(meal)
            $0.settledDays[day.description] = nil
        }
        let dayKcal = nutrients(on: day).kcal ?? 0
        // Friends see the progress against the base goal: the flexible one would reveal steps and workouts from Health.
        let snapshot = CheckInSnapshot(meal: meal, dayKcal: dayKcal, goals: goals)
        let goalJustReached = !wasComplete && trackedSlots(on: day).count == DaySlot.allCases.count && goalMet(on: day)
        for id in friendIDs {
            post(ChatMessage(friendID: id, fromMe: true, date: date, kind: .checkIn(snapshot)))
            if goalJustReached { post(ChatMessage(friendID: id, fromMe: true, date: date.addingTimeInterval(1), kind: .goalReached)) }
        }
        let names = friendIDs.compactMap { id in data.friends.first { $0.id == id }?.name ?? data.groups.first { $0.id == id }?.name }
        toast = isLater ? "\(meal.slot.title) \(forDay(day)) eingetragen" : names.isEmpty ? "Im Tagebuch gespeichert" : "Im Tagebuch · an \(ListFormatter.localizedString(byJoining: names)) gesendet"
        discardDraft()
    }

    /// Gone at once; the toast offers "Rückgängig", so nobody has to confirm anything. The photo goes with the offer.
    func deleteMeal(_ id: UUID) {
        guard let meal = data.meals.first(where: { $0.id == id }) else { return }
        let day = meal.day(calendar: calendar).description, settled = data.settledDays[day]
        mutate { data in
            data.settledDays[day] = nil
            data.meals.removeAll { $0.id == id }
        }
        toast = "\(meal.slot.title) gelöscht"
        deletedMeal = (meal, settled)
    }

    func undoDelete() {
        guard let (meal, settled) = deletedMeal else { return }
        deletedMeal = nil
        mutate { data in
            data.meals.append(meal)
            data.settledDays[meal.day(calendar: calendar).description] = settled
        }
        toast = "\(meal.slot.title) ist wieder da"
    }

    func forgetDeletedMeal() {
        guard let photo = deletedMeal?.meal.photoFile else { return deletedMeal = nil }
        deletedMeal = nil
        removeUnusedPhotos([photo])
    }

    func updateMeal(_ meal: Meal) {
        mutate { data in
            if let index = data.meals.firstIndex(where: { $0.id == meal.id }) {
                // Only what is new in it: an old meal must not bring back older values of your own foods.
                let before = Set(data.meals[index].items.map(\.food))
                Self.remember(meal.items.map(\.food).filter { !before.contains($0) }, in: &data)
                data.meals[index] = meal
            }
            data.settledDays[meal.day(calendar: calendar).description] = nil
        }
    }

    // MARK: Diary

    func meals(on day: LocalDay) -> [Meal] {
        data.meals.filter { $0.day(calendar: calendar) == day }.sorted { ($0.slot, $0.date) < ($1.slot, $1.date) }
    }

    func nutrients(on day: LocalDay) -> Nutrients { Nutrients.sum(meals(on: day).map(\.nutrients)) }

    func goalMet(on day: LocalDay) -> Bool {
        if day < today, let settled = data.settledDays[day.description] { return settled }
        return data.goalRule.isMet(nutrients(on: day), goals: goals(on: day))
    }

    var loggedDays: Set<LocalDay> { Set(data.meals.map { $0.day(calendar: calendar) }) }
    /// Days for your own flame: only what was logged while the day was running – adding something later changes no flame.
    var streakDays: Set<LocalDay> { Set(data.meals.filter { !$0.isAddedLater(calendar: calendar) }.map { $0.day(calendar: calendar) }) }
    var diaryStreak: Int { DiaryStreak.current(loggedDays: streakDays, today: today, calendar: calendar) }

    func water(on day: LocalDay) -> Double { data.water[day.description] ?? 0 }

    func addWater(_ ml: Double, on day: LocalDay) {
        mutate { $0.water[day.description] = max(0, ($0.water[day.description] ?? 0) + ml) }
    }

    func loggedActivities(on day: LocalDay) -> [Activity] {
        data.activities.filter { LocalDay($0.date, calendar: calendar) == day }.sorted { $0.date < $1.date }
    }

    func addActivity(kind: ActivityKind, minutes: Int, on day: LocalDay) {
        let weight = data.profile?.weightKg ?? 70
        let date = day == today ? now() : day.date(calendar: calendar)
        let activity = Activity(date: date, kind: kind, minutes: minutes,
                                kcal: Activity.estimatedKcal(kind: kind, minutes: minutes, weightKg: weight),
                                kcalIsEstimate: true, source: .manual)
        mutate { $0.activities.append(activity) }
    }

    func deleteActivity(_ id: UUID) { mutate { $0.activities.removeAll { $0.id == id } } }

    // MARK: Food lookup helpers

    var recentFoods: [FoodItem] {
        data.recentFoodIDs.compactMap { id in FoodLibrary.food(id: id) ?? data.knownFoods.first { $0.id == id } }
    }

    /// Library, your products and the food table (7 000 names) – off the main thread, so typing never stutters.
    func searchLocal(_ query: String, limit: Int = 40) async -> [FoodItem] {
        let known = data.knownFoods
        return await Task.detached(priority: .userInitiated) { FoodLibrary.searchAll(query, known: known, limit: limit) }.value
    }

    // MARK: Friends & flames

    var friends: [Friend] { data.friends }

    func messages(with friendID: UUID) -> [ChatMessage] {
        data.messages.filter { $0.friendID == friendID }.sorted { $0.date < $1.date }
    }

    /// My side of a friendship per day: the meals sent to that friend.
    func myDays(for friendID: UUID) -> [LocalDay: PersonDay] {
        var days: [LocalDay: PersonDay] = [:]
        for (key, slots) in data.sentSlots[friendID] ?? [:] {
            if let day = LocalDay(key) { days[day] = PersonDay(sentSlots: slots) }
        }
        return days
    }

    func hasSent(_ slot: DaySlot, on day: LocalDay, to friendID: UUID) -> Bool {
        data.sentSlots[friendID]?[day.description]?.contains(slot) ?? false
    }

    func friendDays(for friendID: UUID) -> [LocalDay: PersonDay] {
        var result: [LocalDay: PersonDay] = [:]
        for (key, value) in data.friendDays[friendID] ?? [:] {
            if let day = LocalDay(key) { result[day] = value }
        }
        return result
    }

    /// Files from before `sentSlots` existed: my check-ins were only in the messages.
    private func backfillSentSlots() {
        guard data.sentSlots.isEmpty, data.messages.contains(where: \.fromMe) else { return }
        mutate { data in
            for message in data.messages where message.fromMe {
                guard case .checkIn(let snapshot) = message.kind else { continue }
                data.sentSlots[message.friendID, default: [:]][FlameLog.day(of: snapshot, sent: message.date, calendar: calendar).description, default: []]
                    .insert(snapshot.slot)
            }
        }
    }

    func flame(for friend: Friend) -> FlameState {
        FlameEngine.evaluate(start: friend.since, today: today, me: myDays(for: friend.id), friend: friendDays(for: friend.id),
                             calendar: calendar)
    }

    func sendText(_ text: String, to friendID: UUID) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        post(ChatMessage(friendID: friendID, fromMe: true, date: now(), kind: .text(trimmed)))
    }

    /// Demo friends so the social part can be tried before accounts exist (clearly marked "Demo").
    func addDemoFriends() {
        mutate { DemoData.addFriends(to: &$0, today: today, now: now(), calendar: calendar) }
    }

    func removeDemoFriends() {
        mutate { data in
            let demo = Set(data.friends.filter(\.isDemo).map(\.id))
            data.friends.removeAll { demo.contains($0.id) }
            data.messages.removeAll { demo.contains($0.friendID) }
            for id in demo {
                data.friendDays[id] = nil
                data.sentSlots[id] = nil
            }
            data.removeGroups(Set(data.groups.filter(\.isDemo).map(\.id)))
        }
    }
}
