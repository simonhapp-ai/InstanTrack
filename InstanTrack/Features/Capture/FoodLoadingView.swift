import SwiftUI
import InstanTrackKit

/// Our own loading screen while the AI looks at a photo or a spoken text. Your photo is the plate, food circles around it; with
/// the result everything lands on the plate.
struct FoodLoadingView: View {
    /// How long the ending takes before the results may appear.
    static let ending: Duration = .milliseconds(650)
    /// Shorter would only flash.
    static let minimum: Duration = .milliseconds(1200)

    /// nil = the food was spoken or typed: a microphone sits on the plate.
    let image: UIImage?
    let isDone: Bool

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var start = Date.now
    @State private var progress = 0.0

    private static let foods = ["🥦", "🍅", "🍗", "🍚", "🥑", "🍓", "🥖"]
    private var steps: [String] {
        [image == nil ? "Ich gehe alles durch, was du gesagt hast …" : "Ich schaue mir dein Essen an …",
         "Ich erkenne die einzelnen Teile …", "Ich schätze die Mengen …", "Ich suche die Nährwerte …"]
    }

    var body: some View {
        VStack(spacing: 28) {
            Spacer(minLength: 0)
            GeometryReader { proxy in plate(side: min(proxy.size.width, proxy.size.height)).frame(maxWidth: .infinity, maxHeight: .infinity) }
                .frame(maxHeight: 360)
            VStack(spacing: 18) {
                Text(isDone ? "Fertig!" : steps[step])
                    .font(.title3.weight(.heavy))
                    .multilineTextAlignment(.center)
                    .contentTransition(.opacity)
                    .animation(Theme.Motion.standard, value: isDone)
                    .animation(Theme.Motion.standard, value: step)
                    .frame(minHeight: 56)
                ChunkyProgressBar(value: isDone ? 1 : progress, color: isDone ? Theme.teal : Theme.accent, height: 20)
            }
            .padding(.horizontal, 12)
            Spacer(minLength: 0)
        }
        .padding(20)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.background)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(isDone ? "Fertig" : "Dein Essen wird erkannt")
        .sensoryFeedback(.success, trigger: isDone) { _, done in done }
        .task {
            while !Task.isCancelled {
                progress = LoadingCurve.progress(after: Date.now.timeIntervalSince(start))
                try? await Task.sleep(for: .milliseconds(120))
            }
        }
    }

    private var step: Int {
        switch progress {
        case ..<0.18: 0
        case ..<0.45: 1
        case ..<0.72: 2
        default: 3
        }
    }

    private func plate(side: CGFloat) -> some View {
        let chip = side * 0.16, photo = side * 0.58
        return TimelineView(.animation(paused: reduceMotion || isDone)) { timeline in
            let time = reduceMotion ? 0 : timeline.date.timeIntervalSince(start)
            ZStack {
                ForEach(Array(Self.foods.enumerated()), id: \.offset) { index, food in
                    let angle = Angle.degrees(Double(index) / Double(Self.foods.count) * 360 + time * 26)
                    Text(food)
                        .font(.system(size: chip * 0.56))
                        .frame(width: chip, height: chip)
                        .background(Circle().fill(Theme.cardBackground))
                        .overlay(Circle().strokeBorder(Theme.border, lineWidth: 2))
                        .scaleEffect(1 + 0.1 * sin(time * 3 + Double(index) * 1.7))
                        .rotationEffect(-angle)
                        // The radius only changes at the end: everything lands on the plate.
                        .scaleEffect(isDone ? 0.2 : 1)
                        .offset(y: isDone ? 0 : -(side - chip) / 2)
                        .opacity(isDone ? 0 : 1)
                        .animation(reduceMotion ? nil : Theme.Motion.focus.delay(Double(index) * 0.025), value: isDone)
                        .rotationEffect(angle)
                }
                Group {
                    if let image {
                        Image(uiImage: image).resizable().scaledToFill()
                    } else {
                        Theme.fat.overlay { Image(systemName: "mic.fill").font(.system(size: photo * 0.36, weight: .heavy)).foregroundStyle(.white) }
                    }
                }
                    .frame(width: photo, height: photo)
                    .overlay { if !reduceMotion && !isDone { scanner(time: time, side: photo) } }
                    .clipShape(Circle())
                    .overlay(Circle().strokeBorder(isDone ? Theme.teal : Theme.accent, lineWidth: 6))
                    .overlay(alignment: .bottomTrailing) {
                        if isDone {
                            Image(systemName: "checkmark").font(.system(size: photo * 0.12, weight: .black)).foregroundStyle(.white)
                                .frame(width: photo * 0.27, height: photo * 0.27)
                                .background(Circle().fill(Theme.teal))
                                .transition(.scale)
                        }
                    }
                    .scaleEffect(isDone && !reduceMotion ? 1.08 : 1)
                    .animation(reduceMotion ? nil : Theme.Motion.focus, value: isDone)
            }
            .frame(width: side, height: side)
        }
    }

    /// A line that reads the plate from top to bottom and back.
    private func scanner(time: Double, side: CGFloat) -> some View {
        Rectangle().fill(Theme.accent.opacity(0.22))
            .frame(height: side * 0.2)
            .overlay { Rectangle().fill(Theme.accent).frame(height: 4) }
            .offset(y: -cos(time * 1.9) * side * 0.42)
    }
}
