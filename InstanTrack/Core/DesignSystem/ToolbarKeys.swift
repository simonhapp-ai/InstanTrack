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

/// 🔥 your own logbook streak: lit once today has a meal, grey while today is still open.
struct StreakKey: View {
    let count: Int
    let todayDone: Bool
    let action: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                // The flame "extruded" like the 3D icons: a darker copy just below.
                ZStack {
                    Image(systemName: "flame.fill").foregroundStyle(todayDone ? Theme.flame.edge(0.22) : Theme.borderEdge).offset(y: 1.5)
                    Image(systemName: "flame.fill").foregroundStyle(todayDone ? Theme.flame : Theme.border)
                }
                .font(.system(size: 17, weight: .black))
                .symbolEffect(.bounce, value: reduceMotion ? false : todayDone)
                Text("\(count)")
                    .font(.system(.headline, design: .rounded).weight(.black)).monospacedDigit()
                    .foregroundStyle(todayDone ? Theme.flame : Color.primary)
            }
            .fixedSize()
        }
        .buttonStyle(.toolbarKey)
        .accessibilityLabel("Serie: \(count) \(count == 1 ? "Tag" : "Tage")")
        .accessibilityValue(todayDone ? "Heute gezählt" : "Heute noch offen")
        .accessibilityHint("Öffnet deinen Kalender")
    }
}

/// Plain icon key (calendar, invite).
struct IconKey: View {
    let symbol: String
    let label: String
    var tint: Color = .primary
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 16, weight: .heavy)).foregroundStyle(tint)
        }
        .buttonStyle(.toolbarKey)
        .accessibilityLabel(label)
    }
}

/// Profile & goals, top right in Tagebuch and Freunde.
struct ProfileKey: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        Button { model.isProfilePresented = true } label: {
            Image(systemName: "person.fill")
                .font(.system(size: 16, weight: .heavy))
                .foregroundStyle(.white)
                .frame(width: 34, height: 34)
                .background(Circle().fill(Theme.accent))
                .overlay(Circle().strokeBorder(Theme.accentEdge, lineWidth: 2))
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Profil und Ziele")
    }
}
