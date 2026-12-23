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
    var tab: MainTab = .capture
    /// Profile & goals sheet – opened from the key top right in Tagebuch and Freunde.
    var isProfilePresented = false

    // The meal being put together (first part of the flow) – shown on the review screen.
    var draft: [LoggedFood] = []
    var draftPhoto: UIImage?
    /// Short confirmation after sending ("Im Tagebuch · an Lea gesendet").
    var toast: String?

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

    /// New goals count from today: past days keep how they went, so no flame breaks afterwards.
    func update(goals: DailyGoals, profile: BodyProfile) {
        let past = loggedDays.filter { $0 < today && data.settledDays[$0.description] == nil }
        let results = past.map { ($0.description, goalMet(on: $0)) }
        mutate {
            for (key, met) in results { $0.settledDays[key] = met }
            $0.goals = goals
            $0.profile = profile
        }
    }

    func setInstanTrainConnected(_ on: Bool) { mutate { $0.instanTrainConnected = on } }

    // MARK: Draft (capture → review)

    func addToDraft(_ items: [LoggedFood]) {
        draft.append(contentsOf: items)
        mutate { data in
            for item in items where item.food.source != .library && !data.knownFoods.contains(where: { $0.id == item.food.id }) {
                data.knownFoods.append(item.food)
            }
            for item in items {
                data.recentFoodIDs.removeAll { $0 == item.food.id }
                data.recentFoodIDs.insert(item.food.id, at: 0)
            }
            data.recentFoodIDs = Array(data.recentFoodIDs.prefix(20))
        }
    }

    func updateDraft(_ item: LoggedFood) {
        if let index = draft.firstIndex(where: { $0.id == item.id }) { draft[index] = item }
    }

    func removeFromDraft(_ id: UUID) { draft.removeAll { $0.id == id } }

    func discardDraft() {
        draft = []
        draftPhoto = nil
    }

    var draftNutrients: Nutrients { Nutrients.sum(draft.map(\.nutrients)) }

    /// Saves the draft as a meal (logbook) and sends the check-in to the chosen friends and groups.
    func sendDraft(to friendIDs: [UUID]) {
        guard !draft.isEmpty else { return }
        let date = now()
        let photo = draftPhoto.flatMap(PhotoStore.save)
        let meal = Meal(date: date, slot: DaySlot(date: date, calendar: calendar), items: draft, photoFile: photo, sentTo: friendIDs)
        mutate { $0.meals.append(meal) }
        let dayKcal = nutrients(on: today).kcal ?? 0
        // Friends see the progress against the base goal: the flexible one would reveal steps and workouts from Health.
        let snapshot = CheckInSnapshot(meal: meal, dayKcal: dayKcal, goals: goals)
        let goalJustReached = meal.slot == .evening && goalMet(on: today)
        for id in friendIDs {
            post(ChatMessage(friendID: id, fromMe: true, date: date, kind: .checkIn(snapshot)))
            if goalJustReached { post(ChatMessage(friendID: id, fromMe: true, date: date.addingTimeInterval(1), kind: .goalReached)) }
        }
        let names = friendIDs.compactMap { id in data.friends.first { $0.id == id }?.name ?? data.groups.first { $0.id == id }?.name }
        toast = names.isEmpty ? "Im Tagebuch gespeichert" : "Im Tagebuch · an \(ListFormatter.localizedString(byJoining: names)) gesendet"
        discardDraft()
    }

    func deleteMeal(_ id: UUID) {
        mutate { data in
            for meal in data.meals where meal.id == id { data.settledDays[LocalDay(meal.date, calendar: calendar).description] = nil }
            data.meals.removeAll { $0.id == id }
        }
    }

    func updateMeal(_ meal: Meal) {
        mutate { data in
            if let index = data.meals.firstIndex(where: { $0.id == meal.id }) { data.meals[index] = meal }
            data.settledDays[LocalDay(meal.date, calendar: calendar).description] = nil
        }
    }

    // MARK: Diary

    func meals(on day: LocalDay) -> [Meal] {
        data.meals.filter { LocalDay($0.date, calendar: calendar) == day }.sorted { $0.date < $1.date }
    }

    func nutrients(on day: LocalDay) -> Nutrients { Nutrients.sum(meals(on: day).map(\.nutrients)) }

    func goalMet(on day: LocalDay) -> Bool {
        if day < today, let settled = data.settledDays[day.description] { return settled }
        return data.goalRule.isMet(nutrients(on: day), goals: goals(on: day))
    }

    var loggedDays: Set<LocalDay> { Set(data.meals.map { LocalDay($0.date, calendar: calendar) }) }
    var diaryStreak: Int { DiaryStreak.current(loggedDays: loggedDays, today: today, calendar: calendar) }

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

    func searchLocal(_ query: String) -> [FoodItem] {
        FoodLibrary.search(query, in: FoodLibrary.foods + data.knownFoods)
    }

    // MARK: Friends & flames

    var friends: [Friend] { data.friends }

    func messages(with friendID: UUID) -> [ChatMessage] {
        data.messages.filter { $0.friendID == friendID }.sorted { $0.date < $1.date }
    }

    /// My side of a friendship per day: check-in slots sent to that friend + my goal.
    func myDays(for friendID: UUID) -> [LocalDay: PersonDay] {
        var days: [LocalDay: PersonDay] = [:]
        for (key, slots) in data.sentSlots[friendID] ?? [:] {
            guard let day = Self.day(key) else { continue }
            days[day] = PersonDay(sentSlots: slots, goalMet: goalMet(on: day))
        }
        return days
    }

    func friendDays(for friendID: UUID) -> [LocalDay: PersonDay] {
        var result: [LocalDay: PersonDay] = [:]
        for (key, value) in data.friendDays[friendID] ?? [:] {
            if let day = Self.day(key) { result[day] = value }
        }
        return result
    }

    static func day(_ key: String) -> LocalDay? {
        let parts = key.split(separator: "-").compactMap { Int($0) }
        return parts.count == 3 ? LocalDay(year: parts[0], month: parts[1], day: parts[2]) : nil
    }

    /// Files from before `sentSlots` existed: my check-ins were only in the messages.
    private func backfillSentSlots() {
        guard data.sentSlots.isEmpty, data.messages.contains(where: \.fromMe) else { return }
        mutate { data in
            for message in data.messages where message.fromMe {
                guard case .checkIn(let snapshot) = message.kind else { continue }
                data.sentSlots[message.friendID, default: [:]][LocalDay(message.date, calendar: calendar).description, default: []]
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
