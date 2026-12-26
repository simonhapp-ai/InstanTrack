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
                .badge(model.openPoints.isEmpty ? nil : Text("!"))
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
                ToastView(text: toast, isWarning: model.toastIsWarning,
                          undo: model.deletedMeal == nil ? nil : { withAnimation(Theme.Motion.standard) { model.undoDelete() } })
                    .padding(.top, 8)
                    .transition(.move(edge: .top).combined(with: .opacity))
                    .task(id: model.toastNumber) {
                        // Longer when there is something to tap.
                        guard (try? await Task.sleep(for: .seconds(model.deletedMeal == nil ? 2.6 : 6))) != nil else { return }
                        withAnimation(Theme.Motion.standard) { model.toast = nil }
                    }
            }
        }
        .animation(Theme.Motion.standard, value: model.toast)
    }
}

struct ToastView: View {
    let text: String
    var isWarning = false
    var undo: (() -> Void)?

    var body: some View {
        HStack(spacing: 14) {
            Label(text, systemImage: isWarning ? "exclamationmark.circle.fill" : "checkmark.circle.fill")
                .padding(.vertical, 11)
            if let undo {
                Button(action: undo) {
                    Text("Rückgängig").underline().frame(minHeight: 44).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
            .font(.subheadline.weight(.bold))
            .foregroundStyle(.white)
            .padding(.horizontal, 16)
            .background(Capsule().fill(isWarning ? Theme.negative : Theme.teal))
            .overlay(Capsule().strokeBorder(isWarning ? Theme.negative.edge(0.3) : Theme.tealEdge, lineWidth: 2))
            .padding(.horizontal, 24)
            .accessibilityAddTraits(.isStaticText)
    }
}
