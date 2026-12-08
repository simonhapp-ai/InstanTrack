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

/// Snapchat-like: the camera in the middle, Tagebuch left, Freunde right.
struct MainView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        ZStack(alignment: .bottom) {
            Group {
                switch model.tab {
                case .diary: DiaryView()
                case .capture: CaptureView()
                case .social: SocialView()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .safeAreaInset(edge: .bottom, spacing: 0) { Color.clear.frame(height: model.tab == .capture || model.hidesTabBar ? 0 : 64) }

            if model.tab != .capture && !model.hidesTabBar {
                MainTabBar(tab: $model.tab, dark: false)
            }
        }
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

struct MainTabBar: View {
    @Binding var tab: MainTab
    var dark: Bool

    var body: some View {
        HStack(spacing: 0) {
            item(.diary, title: "Tagebuch", symbol: "book.closed.fill")
            item(.capture, title: "Erfassen", symbol: "camera.fill")
            item(.social, title: "Freunde", symbol: "bubble.left.and.bubble.right.fill")
        }
        .padding(.horizontal, 12)
        .padding(.top, 8)
        .padding(.bottom, 4)
        .background {
            if dark {
                Color.clear
            } else {
                Theme.cardBackground.ignoresSafeArea(edges: .bottom)
                    .overlay(alignment: .top) { Rectangle().fill(Theme.border).frame(height: 1.5) }
            }
        }
    }

    private func item(_ value: MainTab, title: String, symbol: String) -> some View {
        let selected = tab == value
        return Button {
            withAnimation(Theme.Motion.standard) { tab = value }
        } label: {
            VStack(spacing: 3) {
                Image(systemName: symbol).font(.system(size: 21, weight: .bold))
                Text(title).font(.caption2.weight(.heavy))
            }
            .foregroundStyle(dark ? (selected ? Color.white : Color.white.opacity(0.7)) : (selected ? Theme.accent : Color.secondary))
            .frame(maxWidth: .infinity, minHeight: 48)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .sensoryFeedback(.selection, trigger: selected)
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
