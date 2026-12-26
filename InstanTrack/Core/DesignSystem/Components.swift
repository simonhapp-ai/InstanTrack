import SwiftUI
import InstanTrackKit

/// Flat ring (no gradient) for kcal and goal progress; overshoot shows as a darker second lap.
struct ProgressRing<Center: View>: View {
    let value: Double
    var color: Color = Theme.accent
    var lineWidth: CGFloat = 12
    @ViewBuilder var center: Center
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            Circle().stroke(Theme.track, lineWidth: lineWidth)
            Circle()
                .trim(from: 0, to: min(1, max(0, value)))
                .stroke(color, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
            if value > 1 {
                Circle()
                    .trim(from: 0, to: min(1, value - 1))
                    .stroke(color.edge(0.3), style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                    .rotationEffect(.degrees(-90))
            }
            center
        }
        .padding(lineWidth / 2)
        .animation(reduceMotion ? nil : .spring(response: 0.6, dampingFraction: 0.85), value: value)
    }
}

/// One macro column: value, label and a bar against the goal.
struct MacroColumn: View {
    let title: String
    let value: Double?
    let goal: Double?
    let color: Color
    var unit = "g"

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title).font(.caption.weight(.bold)).foregroundStyle(.secondary)
            Text(value.map { "\(Int($0.rounded())) \(unit)" } ?? "– \(unit)")
                .font(.headline.weight(.heavy)).monospacedDigit()
            if let goal, goal > 0 {
                ChunkyProgressBar(value: (value ?? 0) / goal, color: color, height: 8)
                Text("von \(Int(goal)) \(unit)").font(.caption2).foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

/// 🔥 12 – the flame of two friends. Grey while today is open, lit once both are done.
struct FlameBadge: View {
    let count: Int
    let lit: Bool
    var compact = false

    var body: some View {
        HStack(spacing: compact ? 2 : 3) {
            Flame3D(size: compact ? 19 : 25, lit: lit)
            Text("\(count)").monospacedDigit().foregroundStyle(lit ? Theme.flame : .secondary)
        }
        .font((compact ? Font.footnote : .headline).weight(.heavy))
        .fixedSize()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Flamme \(count)\(lit ? "" : ", heute noch offen")")
    }
}

/// The profile picture, or initials on a soft colour as long as there is none.
struct Avatar: View {
    let friend: Friend
    var size: CGFloat = 44

    var body: some View {
        AvatarCircle(image: AvatarStore.shared.image(AppModel.avatarKey(friend.id), version: friend.avatarAt), initials: friend.initials,
                     color: Theme.avatarColors[friend.colorIndex % Theme.avatarColors.count], size: size)
    }
}

struct AvatarCircle: View {
    let image: UIImage?
    let initials: String
    let color: Color
    let size: CGFloat

    /// The asset colour cannot be darkened by `edge` (it would turn into the system blue).
    private var ink: Color { color == Theme.accent ? Theme.accent : color.edge(0.2) }

    var body: some View {
        Group {
            if let image {
                Image(uiImage: image).resizable().scaledToFill()
            } else {
                ZStack {
                    Theme.cardBackground
                    color.opacity(0.2)
                    if initials.isEmpty {
                        Image(systemName: "person.fill").font(.system(size: size * 0.42, weight: .heavy)).foregroundStyle(ink)
                    } else {
                        Text(initials).font(.system(size: size * 0.36, weight: .heavy, design: .rounded)).foregroundStyle(ink)
                    }
                }
            }
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
        .overlay(Circle().strokeBorder(image == nil ? color.opacity(0.35) : Theme.border, lineWidth: size > 60 ? 3 : 1.5))
        .accessibilityHidden(true)
    }
}

/// The one way things unfold in this app: the whole row is the key, the round chevron points down (closed) or up (open)
/// and the content appears directly below. A chevron to the right always means "opens a page" instead.
struct FoldHeader: View {
    let symbol: String
    let tint: Color
    let title: String
    let detail: String
    let isOpen: Bool
    var canOpen = true
    let toggle: () -> Void

    var body: some View {
        Button { withAnimation(Theme.Motion.focus) { toggle() } } label: {
            HStack(spacing: 12) {
                IconTile(symbol: symbol, tint: tint, size: 40)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.headline).lineLimit(1).minimumScaleFactor(0.8)
                    Text(detail).font(.subheadline).foregroundStyle(.secondary).monospacedDigit().lineLimit(1).minimumScaleFactor(0.8)
                }
                Spacer(minLength: 4)
                if canOpen {
                    Image(systemName: "chevron.down").font(.subheadline.weight(.heavy)).foregroundStyle(Theme.accent)
                        .rotationEffect(.degrees(isOpen ? 180 : 0))
                        .frame(width: 34, height: 34)
                        .background(Circle().fill(Theme.accentSoft))
                }
            }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!canOpen)
        .accessibilityElement(children: .combine)
        .accessibilityValue(canOpen ? (isOpen ? "ausgeklappt" : "eingeklappt") : "")
    }
}

/// Small capsule label ("geschätzt", "Produktangabe").
struct SourceTag: View {
    let text: String
    var color: Color = .secondary

    var body: some View {
        Text(text)
            .font(.caption2.weight(.bold))
            .lineLimit(1)
            .fixedSize()
            .foregroundStyle(color)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(Capsule().fill(color.opacity(0.12)))
    }
}

extension Double {
    /// "1 234" style without decimals.
    var kcalText: String { Int(rounded()).formatted(.number.grouping(.automatic)) }
}

extension View {
    /// "Fertig" on the right of every viewer sheet.
    func doneButton(_ action: @escaping () -> Void) -> some View {
        toolbar {
            ToolbarItem(placement: .confirmationAction) { Button("Fertig", action: action).fontWeight(.bold) }
        }
    }
}
