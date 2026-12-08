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

/// 🔥 12 – flames between friends.
struct FlameBadge: View {
    let count: Int
    var atRisk = false
    var compact = false

    var body: some View {
        HStack(spacing: 3) {
            Image(systemName: atRisk ? "flame" : "flame.fill")
                .foregroundStyle(count == 0 ? Color.secondary : Theme.flame)
            Text("\(count)").monospacedDigit()
        }
        .font((compact ? Font.subheadline : .headline).weight(.heavy))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(count) Flammen\(atRisk ? ", heute noch offen" : "")")
    }
}

/// Initials in a coloured circle – friends need no photo.
struct Avatar: View {
    let friend: Friend
    var size: CGFloat = 44

    var body: some View {
        let color = Theme.avatarColors[friend.colorIndex % Theme.avatarColors.count]
        Text(friend.initials)
            .font(.system(size: size * 0.38, weight: .heavy, design: .rounded))
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(Circle().fill(color))
            .overlay(Circle().strokeBorder(color.edge(0.25), lineWidth: 2))
            .accessibilityHidden(true)
    }
}

/// Three dots for morning · midday · evening check-ins.
struct SlotDots: View {
    let sent: Set<DaySlot>
    var color: Color = Theme.teal

    var body: some View {
        HStack(spacing: 4) {
            ForEach(DaySlot.allCases, id: \.self) { slot in
                Image(systemName: slot.symbol)
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(sent.contains(slot) ? .white : Color.secondary)
                    .frame(width: 20, height: 20)
                    .background(Circle().fill(sent.contains(slot) ? color : Theme.track))
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Check-ins: " + DaySlot.allCases.map { "\($0.title) \(sent.contains($0) ? "gesendet" : "offen")" }.joined(separator: ", "))
    }
}

/// Small capsule label ("geschätzt", "Produktangabe").
struct SourceTag: View {
    let text: String
    var color: Color = .secondary

    var body: some View {
        Text(text)
            .font(.caption2.weight(.bold))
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
