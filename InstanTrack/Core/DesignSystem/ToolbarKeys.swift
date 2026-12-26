import SwiftUI

/// Small capsule key for the top bar (as in InstanTrain): neutral face, outline, darker edge.
struct ToolbarKeyStyle: ButtonStyle {
    var circle = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .padding(.horizontal, circle ? 0 : 12)
            .frame(minWidth: circle ? 36 : 44, minHeight: circle ? 36 : 34)
            .contentShape(Capsule())
            .chunky(.neutral, shape: Capsule(), pressed: configuration.isPressed, lip: 3)
            // The toolbar proposes less width than the content needs – the key keeps its own size.
            .fixedSize()
            .sensoryFeedback(.impact(weight: .light, intensity: 0.7), trigger: configuration.isPressed) { _, new in new }
    }
}

extension ButtonStyle where Self == ToolbarKeyStyle {
    static var toolbarKey: ToolbarKeyStyle { ToolbarKeyStyle() }
    static var toolbarKeyCircle: ToolbarKeyStyle { ToolbarKeyStyle(circle: true) }
}

/// A toolbar key as its own capsule – inside the shared glass pill of the iOS 26 toolbar the 3D key gets
/// clipped and tinted.
struct KeyToolbarItem<Content: View>: ToolbarContent {
    let placement: ToolbarItemPlacement
    @ViewBuilder let content: () -> Content

    var body: some ToolbarContent {
        if #available(iOS 26, *) {
            ToolbarItem(placement: placement, content: content).sharedBackgroundVisibility(.hidden)
        } else {
            ToolbarItem(placement: placement, content: content)
        }
    }
}

/// 🔥 your own logbook streak: lit once today has a meal, grey while today is still open. One key for streak and calendar –
/// both live on the same page.
struct StreakKey: View {
    let count: Int
    let todayDone: Bool
    let action: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Flame3D(size: 25, lit: todayDone)
                    .phaseAnimator([1.0, 1.25, 1.0], trigger: reduceMotion ? false : todayDone) { flame, scale in flame.scaleEffect(scale) }
                        animation: { _ in Theme.Motion.standard }
                    .padding(.horizontal, -2)
                Text("\(count)")
                    .font(.system(.headline, design: .rounded).weight(.black)).monospacedDigit()
                    .foregroundStyle(todayDone ? Theme.flame : Color.primary)
                Rectangle().fill(Theme.border).frame(width: 2, height: 16).padding(.horizontal, 3)
                Image(systemName: "calendar").font(.system(size: 16, weight: .heavy)).foregroundStyle(.secondary)
            }
            .fixedSize()
        }
        .buttonStyle(.toolbarKey)
        .accessibilityLabel("Serie und Kalender: \(count) \(count == 1 ? "Tag" : "Tage")")
        .accessibilityValue(todayDone ? "Heute gezählt" : "Heute noch offen")
        .accessibilityHint("Öffnet deinen Kalender")
    }
}

/// Profile & goals, top right in Tagebuch and Freunde – in the system's Liquid Glass (as in InstanTrain): it gives way under the finger.
struct ProfileToolbarItem: ToolbarContent {
    /// Something important is missing: a red "!". The glass would clip it, so iOS 26 draws it as the item's own badge.
    let needsAttention: Bool

    var body: some ToolbarContent {
        if #available(iOS 26, *) {
            ToolbarItem(placement: .topBarTrailing) { ProfileKey(showsMark: false).badge(needsAttention ? Text("!").accessibilityLabel("Es fehlt noch eine Angabe") : nil) }
        } else {
            ToolbarItem(placement: .topBarTrailing) { ProfileKey(showsMark: needsAttention) }
        }
    }
}

private struct ProfileKey: View {
    let showsMark: Bool
    @Environment(AppModel.self) private var model

    var body: some View {
        Button { model.isProfilePresented = true } label: {
            MyAvatar(size: 34)
                .overlay(alignment: .topTrailing) { if showsMark { OpenMark().offset(x: 4, y: -4) } }
                .contentShape(Circle().inset(by: -5))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Profil und Ziele")
        .accessibilityValue(model.openPoints.isEmpty ? "" : "Es fehlt noch eine Angabe")
    }
}

/// The small red "!": the app is missing something important (`OpenPoint`).
struct OpenMark: View {
    var size: CGFloat = 17

    var body: some View {
        Image(systemName: "exclamationmark").font(.system(size: size * 0.6, weight: .black)).foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(Circle().fill(Theme.negative))
            .overlay(Circle().strokeBorder(Theme.background, lineWidth: 1.5).padding(-1.5))
            .accessibilityHidden(true)
    }
}

/// My own picture (or a neutral person in the brand colour).
struct MyAvatar: View {
    @Environment(AppModel.self) private var model
    let size: CGFloat

    var body: some View {
        AvatarCircle(image: model.myAvatar, initials: "", color: Theme.accent, size: size)
    }
}
