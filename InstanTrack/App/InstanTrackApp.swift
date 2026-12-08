import SwiftUI
import InstanTrackKit

@main
struct InstanTrackApp: App {
    @State private var model: AppModel = UIPreview.makeModel()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(model)
                .fontDesign(.rounded)
                .tint(Theme.accent)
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
        guard let name else { return AppModel() }
        let calendar = Calendar.current
        if name.hasPrefix("onboarding") || name == "welcome" || name == "permissions" {
            return AppModel(store: LocalStore(fileName: "preview.json"), data: AppData())
        }
        let model = AppModel(store: LocalStore(fileName: "preview.json"), data: DemoData.preview(now: .now, calendar: calendar))
        switch name {
        case "diary", "calendar": model.tab = .diary
        case "profile": model.tab = .diary; model.isProfilePresented = true
        case "social", "chat": model.tab = .social
        case "review": model.draft = DemoData.previewDraft
        default: model.tab = .capture
        }
        return model
    }
}
