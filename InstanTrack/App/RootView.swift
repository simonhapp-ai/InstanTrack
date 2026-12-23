import SwiftUI
import InstanTrackKit

struct RootView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        if model.data.onboardingDone {
            MainView()
        } else {
            OnboardingFlow()
        }
    }
}

/// Snapchat-like: the camera in the middle (where the app always starts), Tagebuch left, Freunde right.
/// The native tab bar (Liquid Glass on iOS 26); over the camera it turns dark with the capture world.
struct MainView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        @Bindable var model = model
        TabView(selection: $model.tab) {
            Tab("Tagebuch", systemImage: "book.closed.fill", value: MainTab.diary) { DiaryView() }
            Tab("Erfassen", systemImage: "camera.fill", value: MainTab.capture) { CaptureView() }
            Tab("Freunde", systemImage: "bubble.left.and.bubble.right.fill", value: MainTab.social) { SocialView() }
        }
        .tint(Theme.accent)
        .preferredColorScheme(model.tab == .capture ? .dark : nil)
        .sensoryFeedback(.selection, trigger: model.tab)
        // The camera opens with the app and stays open behind the other tabs.
        .task(id: scenePhase) { if scenePhase == .active { await CameraController.shared.start() } }
        .sheet(isPresented: $model.isProfilePresented) { ProfileSheet() }
        .overlay(alignment: .top) {
            if let toast = model.toast {
                ToastView(text: toast)
                    .padding(.top, 8)
                    .transition(.move(edge: .top).combined(with: .opacity))
                    .task {
                        try? await Task.sleep(for: .seconds(2.6))
                        withAnimation(Theme.Motion.standard) { model.toast = nil }
                    }
            }
        }
        .animation(Theme.Motion.standard, value: model.toast)
    }
}

struct ToastView: View {
    let text: String

    var body: some View {
        Label(text, systemImage: "checkmark.circle.fill")
            .font(.subheadline.weight(.bold))
            .foregroundStyle(.white)
            .padding(.horizontal, 16)
            .padding(.vertical, 11)
            .background(Capsule().fill(Theme.teal))
            .overlay(Capsule().strokeBorder(Theme.tealEdge, lineWidth: 2))
            .padding(.horizontal, 24)
            .accessibilityAddTraits(.isStaticText)
    }
}
