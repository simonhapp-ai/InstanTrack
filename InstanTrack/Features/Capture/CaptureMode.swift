import SwiftUI

/// The four ways in – swiped or tapped like lenses next to the shutter. In this order all four are visible at the start (Foto).
enum CaptureMode: String, CaseIterable, Identifiable, Hashable {
    case barcode, photo, voice, search
    var id: Self { self }

    var title: String {
        switch self {
        case .photo: "Foto"
        case .barcode: "Barcode"
        case .voice: "Sprechen"
        case .search: "Suchen"
        }
    }

    var symbol: String {
        switch self {
        case .photo: "camera.fill"
        case .barcode: "barcode.viewfinder"
        case .voice: "mic.fill"
        case .search: "magnifyingglass"
        }
    }

    var hint: String {
        switch self {
        case .photo: "Foto von deinem Teller"
        case .barcode: "Barcode in den Rahmen halten"
        case .voice: "Gedrückt halten und sprechen"
        case .search: "Lebensmittel suchen"
        }
    }

    var tint: Color {
        switch self {
        case .photo: Theme.accent
        case .barcode: Theme.teal
        case .voice: Theme.fat
        case .search: Theme.gold
        }
    }
}

/// Snapchat-style lens row: the centred mode is the shutter; swipe or tap the others, each with its name below. In
/// "Sprechen" the shutter is a walkie-talkie: it records as long as it is held.
struct ModeCarousel: View {
    @Binding var mode: CaptureMode
    let speech: SpeechTranscriber
    let shutter: () -> Void
    let hold: () -> Void
    let release: () -> Void

    @State private var scrolled: CaptureMode?
    private let item: CGFloat = 62
    private let ring: CGFloat = 92

    private var isRecording: Bool { speech.isListening }
    /// Pressed, recording or writing the last words: nothing may scroll away under the finger.
    private var isHeld: Bool { speech.isListening || speech.isBusy }

    var body: some View {
        GeometryReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 19) {
                    ForEach(CaptureMode.allCases) { option in
                        // No `Button`: it would swallow the hold.
                        lens(option)
                        .contentShape(Circle())
                        .onTapGesture { if option == mode { shutter() } else { withAnimation(Theme.Motion.standard) { mode = option } } }
                        .gesture(HoldGesture(isEnabled: option == .voice && mode == .voice, began: hold, ended: release))
                        .opacity(isHeld && option != mode ? 0 : 1)
                        .id(option)
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel(option == mode ? actionLabel : "Modus \(option.title)")
                        .accessibilityAddTraits(.isButton)
                    }
                }
                .scrollTargetLayout()
                .frame(height: ring + 8)
            }
            .scrollDisabled(isHeld)
            // The active lens grows a little – never cut it off at the top and bottom.
            .scrollClipDisabled()
            .contentMargins(.horizontal, (proxy.size.width - item) / 2, for: .scrollContent)
            .scrollTargetBehavior(.viewAligned)
            .scrollPosition(id: $scrolled, anchor: .center)
            .overlay {
                // The shutter ring stays in the middle; the lens under it is the active mode.
                Circle()
                    .strokeBorder(isRecording ? Theme.negative : Color.white, lineWidth: 6)
                    .frame(width: ring, height: ring)
                    .allowsHitTesting(false)
                    .scaleEffect(isRecording ? 1.08 + 0.1 * (speech.levels.last ?? 0) : 1)
                    .animation(Theme.Motion.standard, value: isRecording)
            }
        }
        .frame(height: ring + 8)
        .padding(.bottom, 20)
        .onAppear { scrolled = mode }
        .onChange(of: scrolled) { _, new in if let new, new != mode { mode = new } }
        .onChange(of: mode) { _, new in if scrolled != new { withAnimation(Theme.Motion.standard) { scrolled = new } } }
        .sensoryFeedback(.selection, trigger: mode)
        // A firm tap when the microphone really runs, a double one when it stops.
        .sensoryFeedback(trigger: isRecording) { _, now in now ? .impact(weight: .heavy) : .success }
    }

    private var actionLabel: String {
        switch mode {
        case .photo: "Foto aufnehmen"
        case .barcode: "Barcode eintippen"
        case .voice: isRecording ? "Aufnahme beenden und auswerten" : "Aufnahme starten"
        case .search: "Suchen"
        }
    }

    private func lens(_ option: CaptureMode) -> some View {
        let active = option == mode
        // Every lens is a solid dot in its own colour – the active one sits inside the shutter ring.
        let fill = option == .photo ? Color.white : option == .voice && isRecording ? Theme.negative : option.tint
        return Image(systemName: option.symbol)
            .font(.system(size: active ? 26 : 24, weight: .heavy))
            .foregroundStyle(option == .photo ? Theme.cameraBackground : .white)
            .frame(width: item, height: item)
            .background(Circle().fill(fill))
            .shadow(color: .black.opacity(active ? 0 : 0.35), radius: 6, y: 2)
            .scaleEffect(active ? 1.06 : 0.86)
            .animation(Theme.Motion.standard, value: active)
            .overlay(alignment: .bottom) {
                Text(option.title)
                    .font(.caption.weight(active ? .heavy : .bold))
                    .foregroundStyle(.white.opacity(active ? 1 : 0.7))
                    .fixedSize()
                    .offset(y: active ? 40 : 26)
                    .opacity(isHeld ? 0 : 1)
            }
    }
}

/// The barcode frame over the camera image.
struct BarcodeFrame: View {
    var body: some View {
        Corners(radius: 22, arm: 18)
            .stroke(Color.white, style: StrokeStyle(lineWidth: 5, lineCap: .round, lineJoin: .round))
            .frame(width: 280, height: 170)
            .overlay {
                Rectangle().fill(Theme.teal).frame(height: 3).padding(.horizontal, 26)
            }
            .accessibilityHidden(true)
    }

    /// Four rounded corners, each with two short arms.
    nonisolated private struct Corners: Shape {
        let radius: CGFloat
        let arm: CGFloat

        func path(in rect: CGRect) -> Path {
            var path = Path()
            let corners: [(x: CGFloat, y: CGFloat, dx: CGFloat, dy: CGFloat)] = [
                (rect.minX, rect.minY, 1, 1), (rect.maxX, rect.minY, -1, 1), (rect.maxX, rect.maxY, -1, -1), (rect.minX, rect.maxY, 1, -1),
            ]
            for (x, y, dx, dy) in corners {
                path.move(to: CGPoint(x: x, y: y + dy * (radius + arm)))
                path.addLine(to: CGPoint(x: x, y: y + dy * radius))
                path.addQuadCurve(to: CGPoint(x: x + dx * radius, y: y), control: CGPoint(x: x, y: y))
                path.addLine(to: CGPoint(x: x + dx * (radius + arm), y: y))
            }
            return path
        }
    }
}
