import SwiftUI
import InstanTrackKit

// Tasteful, non-blocking gamification: rings, the coach, streak and trend badges.
// Nothing here is shown inside the set logger except the inline PR badge.

/// A Yazio-style progress ring that fills smoothly when the value changes.
struct ProgressRing<Label: View>: View {
    let value: Double
    let total: Double
    var color: Color = Theme.accent
    var lineWidth: CGFloat = 10
    @ViewBuilder var label: () -> Label
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var fraction: Double { total > 0 ? min(1, max(0, value / total)) : 0 }

    var body: some View {
        ZStack {
            Circle().stroke(Theme.track, lineWidth: lineWidth)
            Circle()
                .trim(from: 0, to: fraction)
                .stroke(color, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .animation(reduceMotion ? nil : .spring(response: 0.6, dampingFraction: 0.8), value: fraction)
            label()
        }
        .accessibilityElement(children: .combine)
    }
}

extension ProgressRing where Label == EmptyView {
    init(value: Double, total: Double, color: Color = Theme.accent, lineWidth: CGFloat = 10) {
        self.init(value: value, total: total, color: color, lineWidth: lineWidth) { EmptyView() }
    }
}

/// Ring + caption, e.g. "1.240 / 2.400 kcal".
struct RingStat: View {
    let title: String
    let value: Double
    let total: Double?
    let unit: String
    var color: Color = Theme.accent

    var body: some View {
        VStack(spacing: 6) {
            ProgressRing(value: value, total: total ?? max(value, 1), color: color, lineWidth: 9) {
                VStack(spacing: 0) {
                    Text(value.roundedText).font(.subheadline.weight(.heavy)).monospacedDigit().minimumScaleFactor(0.6)
                    Text(unit).font(.caption2).foregroundStyle(.secondary)
                }
                .padding(6)
            }
            .frame(width: 72, height: 72)
            Text(title).font(.caption.weight(.bold))
            if let total {
                Text("von \(total.roundedText)").font(.caption2).foregroundStyle(.secondary).monospacedDigit()
            } else {
                Text("kein Ziel").font(.caption2).foregroundStyle(.tertiary)
            }
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(title): \(value.roundedText) \(unit)\(total.map { " von \($0.roundedText)" } ?? "")")
    }
}

// MARK: - Coach

/// The InstanTrack coach: a small, friendly orange character in the brand colours.
/// Only on resting/overview screens (Home, Nutrition, summary) – never in the set logger.
struct CoachMark: View {
    enum Mood { case happy, proud, calm }
    var mood: Mood = .happy
    var size: CGFloat = 48

    var body: some View {
        ZStack {
            // Body: flat brand orange on a darker edge – the same 3D language as the buttons.
            RoundedRectangle(cornerRadius: size * 0.42, style: .continuous)
                .fill(Theme.accentEdge)
                .frame(width: size, height: size * 0.92)
                .offset(y: size * 0.06)
            RoundedRectangle(cornerRadius: size * 0.42, style: .continuous)
                .fill(Theme.accent)
                .frame(width: size, height: size * 0.92)
            // Headband – a hint of sport.
            Capsule().fill(.white.opacity(0.92))
                .frame(width: size * 0.86, height: size * 0.11)
                .offset(y: -size * 0.24)
            // Eyes
            HStack(spacing: size * 0.2) {
                eye
                eye
            }
            .offset(y: -size * 0.02)
            // Mouth
            Mouth(open: mood == .proud)
                .stroke(.white, style: StrokeStyle(lineWidth: size * 0.06, lineCap: .round))
                .frame(width: size * 0.3, height: size * 0.12)
                .offset(y: size * 0.18)
            // Cheeks
            HStack(spacing: size * 0.46) {
                Circle().fill(.white.opacity(0.25)).frame(width: size * 0.12)
                Circle().fill(.white.opacity(0.25)).frame(width: size * 0.12)
            }
            .offset(y: size * 0.1)
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }

    @ViewBuilder private var eye: some View {
        if mood == .calm {
            Capsule().fill(.white).frame(width: size * 0.13, height: size * 0.05)
        } else {
            Capsule().fill(.white).frame(width: size * 0.1, height: size * 0.16)
        }
    }

    nonisolated private struct Mouth: Shape {
        var open: Bool
        func path(in rect: CGRect) -> Path {
            var path = Path()
            path.move(to: CGPoint(x: rect.minX, y: rect.minY))
            path.addQuadCurve(to: CGPoint(x: rect.maxX, y: rect.minY),
                              control: CGPoint(x: rect.midX, y: rect.maxY * (open ? 2.2 : 1.6)))
            return path
        }
    }
}

/// Coach + a speech bubble with one short, context-based line. Tap-through is optional; never modal.
struct CoachCard: View {
    let message: CoachMessage
    var action: (() -> Void)?

    var body: some View {
        HStack(alignment: .center, spacing: 6) {
            CoachMark(mood: message.mood == .celebrate ? .proud : (message.mood == .rest ? .calm : .happy), size: 50)
            HStack(spacing: 0) {
                BubbleTail()
                    .fill(Theme.cardBackground)
                    .overlay(BubbleTail().stroke(Theme.border, lineWidth: 2))
                    .frame(width: 10, height: 16)
                    .offset(x: 2)
                    .zIndex(1)
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(message.title).font(.subheadline.weight(.heavy))
                        Text(message.text).font(.footnote).foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 0)
                    if action != nil {
                        Image(systemName: "chevron.right").font(.caption.weight(.bold)).foregroundStyle(.tertiary)
                    }
                }
                .padding(12)
                .cardSurface(corner: 16)
            }
        }
        .contentShape(Rectangle())
        .onTapGesture { action?() }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(action != nil ? .isButton : [])
    }

    /// Small triangle pointing at the coach; the inner edge is covered by the bubble.
    nonisolated private struct BubbleTail: Shape {
        nonisolated func path(in rect: CGRect) -> Path {
            var path = Path()
            path.move(to: CGPoint(x: rect.maxX, y: rect.minY))
            path.addLine(to: CGPoint(x: rect.minX, y: rect.midY))
            path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
            return path
        }
    }
}

// MARK: - Toolbar badges

/// 🔥 food streak: lit once something is logged today, outlined while today is still open.
struct FoodStreakBadge: View {
    let streak: Streak
    let action: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Image(systemName: "flame.fill")
                    .symbolEffect(.bounce, value: reduceMotion ? false : streak.isCurrentDone)
                Text("\(streak.count)").monospacedDigit()
            }
            .font(.subheadline.weight(.heavy))
            .fixedSize()
            .padding(.horizontal, 10)
            .frame(minWidth: 44, minHeight: 32)
        }
        .buttonStyle(.chunky(streak.isCurrentDone ? .primary : .neutral))
        .accessibilityLabel("Essens-Serie: \(streak.count) \(streak.count == 1 ? "Tag" : "Tage")")
        .accessibilityValue(streak.isCurrentDone ? "Heute gezählt" : "Heute noch offen")
        .accessibilityHint("Öffnet deinen Monat: Essen und Training pro Tag")
    }
}

/// Weekly trend arrow: green up, grey steady, red down.
struct WeekTrendBadge: View {
    let result: WeekTrendResult
    let action: () -> Void

    private var palette: ChunkyPalette {
        switch result.trend {
        case .up: .success
        case .steady: .neutral
        case .down: .destructive
        }
    }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 3) {
                Image(systemName: result.trend.symbol).font(.subheadline.weight(.black))
                Text("7T").font(.caption2.weight(.heavy))
            }
            .fixedSize()
            .padding(.horizontal, 9)
            .frame(minWidth: 44, minHeight: 32)
        }
        .buttonStyle(.chunky(palette))
        .accessibilityLabel("Wochentrend: \(trendName)")
        .accessibilityValue(result.reason)
        .accessibilityHint("Öffnet den Fortschritt der letzten 7 Tage")
    }

    private var trendName: String {
        switch result.trend {
        case .up: "aufwärts"
        case .steady: "gleichbleibend"
        case .down: "abwärts"
        }
    }
}
