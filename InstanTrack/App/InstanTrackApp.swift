import SwiftUI
import InstanTrackKit

@main
struct InstanTrackApp: App {
    @State private var model: AppModel = UIPreview.makeModel()
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(model)
                .fontDesign(.rounded)
                .tint(Theme.accent)
                .onOpenURL { model.handle(url: $0) }
                .task {
                    // 7 000 foods: read before the first search needs them.
                    Task.detached(priority: .utility) { FoodTable.warmUp() }
                    await model.restoreAccount()
                    await model.syncSocial()
                }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                Task { await model.syncSocial() }
                Task { await remind() }
                // A week back: a watch often delivers yesterday's workouts later.
                Task { await model.refreshMovement(days: AppModel.settleAfterDays) }
            } else if phase == .background {
                model.forgetDeletedMeal()
            }
        }
        // A meal that is in the diary needs no reminder any more.
        .onChange(of: model.trackedSlots(on: model.today)) { _, _ in Task { await remind() } }
    }

    private func remind() async {
        await Reminders.refresh(hasFriends: model.friends.contains { !$0.isDemo }, trackedToday: model.trackedSlots(on: model.today))
    }
}

/// Debug screenshots without tapping: `-uiPreview <name>` (see CLAUDE.md).
enum UIPreview {
    static var name: String? {
        #if DEBUG
        let args = ProcessInfo.processInfo.arguments
        if let index = args.firstIndex(of: "-uiPreview"), index + 1 < args.count { return args[index + 1] }
        #endif
        return nil
    }

    static func makeModel() -> AppModel {
        guard let name else { 
            let model = AppModel(backend: BackendConfiguration.load().map { SupabaseSocialBackend(configuration: $0) },
                                 movementStore: MovementStore())
            model.readMovement = { [weak model] date in
                await HealthService.shared.movement(on: date, weightKg: model?.data.profile?.weightKg ?? 70)
            }
            return model
        }
        let calendar = Calendar.current
        if name.hasPrefix("onboarding") || name == "welcome" || name == "permissions" {
            return AppModel(store: LocalStore(fileName: "preview.json"), data: AppData())
        }
        let model = AppModel(store: LocalStore(fileName: "preview.json"), data: DemoData.preview(now: .now, calendar: calendar))
        model.movement = DemoData.movement(today: model.today)
        switch name {
        case "diary", "diary-water", "diary-movement", "diary-meal", "calendar": model.tab = .diary
        case "diary-question", "everyday": model.tab = .diary; model.mutate { $0.profile?.everyday = nil }
        case "diary-empty": model.tab = .diary; model.mutate { data in data.meals.removeAll { calendar.isDateInToday($0.date) } }
        case "profile", "profile-goals": model.tab = .diary; model.isProfilePresented = true
        case "social": model.tab = .social
        case "profile-open", "diary-open":
            model.tab = .diary
            model.isProfilePresented = name == "profile-open"
            model.mutate {
                $0.account = Account(userID: UUID(), email: "lea@example.com", displayName: "Lea", friendCode: "K7PX4M2Q")
                $0.profile?.everyday = nil
            }
        case let snap where snap.hasPrefix("snap-"):
            model.tab = .social
            #if DEBUG
            model.mutate { DemoData.snap(snap, in: &$0, now: .now) }
            #endif
        case "social-news":
            model.tab = .social
            #if DEBUG
            model.mutate { DemoData.snap("snap-many", in: &$0, now: .now) }
            #endif
        case "chat", "friend", "group", "group-new", "group-info", "chat-react":
            model.tab = .social
            #if DEBUG
            model.mutate { DemoData.openChats(in: &$0, now: .now, calendar: calendar) }
            #endif
        case "profile-account":
            model.tab = .diary
            model.isProfilePresented = true
            model.mutate { $0.account = Account(userID: UUID(), email: "lea@example.com", displayName: "Lea", friendCode: "K7PX4M2Q", score: 128) }
            #if DEBUG
            model.setAvatar(DemoData.previewPhoto("🥑"))
            #endif
        case "social-account":
            model.tab = .social
            model.mutate { $0.account = Account(userID: UUID(), email: "lea@example.com", displayName: "Lea", friendCode: "K7PX4M2Q") }
        case "add-friend":
            model.tab = .social
            model.mutate { $0.account = Account(userID: UUID(), email: "lea@example.com", displayName: "Lea", friendCode: "K7PX4M2Q") }
            model.pendingFriendCode = ""
        case "photo-consent", "text-consent":
            model.mutate { $0.account = Account(userID: UUID(), email: "lea@example.com", displayName: "Lea", friendCode: "K7PX4M2Q") }
        case "review-later", "capture-later":
            model.startMeal(.evening, on: model.today.adding(days: -1))
            if name == "review-later" { model.draft = DemoData.previewDraft }
        case "diary-past": model.tab = .diary
        case "diary-undo":
            model.tab = .diary
            if let id = model.meals(on: model.today).first?.id { model.deleteMeal(id) }
        case "diary-nosteps": model.tab = .diary; model.movement = [:]
        case "review", "review-swap", "review-values": model.draft = DemoData.previewDraft
        case "review-photo", "review-amount":
            model.draft = FoodResolver.resolve([
                RecognizedFood(name: "Reis", grams: 200, kcalPer100: 130),
                RecognizedFood(name: "Hähnchen", grams: 150, kcalPer100: 250, proteinPer100: 25, carbsPer100: 10, fatPer100: 12),
                RecognizedFood(name: "Gemüse", grams: 100, kcalPer100: 35),
                RecognizedFood(name: "Currysoße mit Kokosmilch", grams: 180, kcalPer100: 130, low: 90, high: 250),
            ], known: [], origin: .photo, learner: model.portionLearner)
        default: model.tab = .capture
        }
        return model
    }
}
