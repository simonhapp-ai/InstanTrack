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
                    await model.restoreAccount()
                    await model.syncSocial()
                }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                Task { await model.syncSocial() }
                // A week back: a watch often delivers yesterday's workouts later.
                Task { await model.refreshMovement(days: AppModel.settleAfterDays) }
            }
        }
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
        case "diary", "calendar": model.tab = .diary
        case "diary-question", "everyday": model.tab = .diary; model.mutate { $0.profile?.everyday = nil }
        case "profile": model.tab = .diary; model.isProfilePresented = true
        case "social": model.tab = .social
        case "chat", "group", "group-new", "group-info", "chat-react":
            model.tab = .social
            #if DEBUG
            model.mutate { DemoData.openChats(in: &$0, now: .now, calendar: calendar) }
            #endif
        case "profile-account":
            model.tab = .diary
            model.isProfilePresented = true
            model.mutate { $0.account = Account(userID: UUID(), email: "lea@example.com", displayName: "Lea", friendCode: "K7PX4M2Q") }
        case "social-account":
            model.tab = .social
            model.mutate { $0.account = Account(userID: UUID(), email: "lea@example.com", displayName: "Lea", friendCode: "K7PX4M2Q") }
        case "add-friend":
            model.tab = .social
            model.mutate { $0.account = Account(userID: UUID(), email: "lea@example.com", displayName: "Lea", friendCode: "K7PX4M2Q") }
            model.pendingFriendCode = ""
        case "photo-consent":
            model.mutate { $0.account = Account(userID: UUID(), email: "lea@example.com", displayName: "Lea", friendCode: "K7PX4M2Q") }
        case "review": model.draft = DemoData.previewDraft
        default: model.tab = .capture
        }
        return model
    }
}
