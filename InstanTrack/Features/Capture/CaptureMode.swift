import SwiftUI

/// The four ways in – swiped like lenses next to the shutter, or picked from the menu.
enum CaptureMode: String, CaseIterable, Identifiable, Hashable {
    case photo, barcode, voice, search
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
        case .voice: "Sag einfach, was du gegessen hast"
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

/// Snapchat-style lens row: the centred mode is the shutter; swipe or tap the others.
struct ModeCarousel: View {
    @Binding var mode: CaptureMode
    var isListening: Bool
    let shutter: () -> Void

    @State private var scrolled: CaptureMode?
    private let item: CGFloat = 62
    private let ring: CGFloat = 92

    var body: some View {
        GeometryReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 22) {
                    ForEach(CaptureMode.allCases) { option in
                        Button {
                            if option == mode { shutter() } else { withAnimation(Theme.Motion.standard) { mode = option } }
                        } label: {
                            lens(option)
                        }
                        .buttonStyle(.plain)
                        .id(option)
                        .accessibilityLabel(option == mode ? actionLabel : "Modus \(option.title)")
                    }
                }
                .scrollTargetLayout()
                .frame(height: ring + 8)
            }
            // The active lens grows a little – never cut it off at the top and bottom.
            .scrollClipDisabled()
            .contentMargins(.horizontal, (proxy.size.width - item) / 2, for: .scrollContent)
            .scrollTargetBehavior(.viewAligned)
            .scrollPosition(id: $scrolled, anchor: .center)
            .overlay {
                // The shutter ring stays in the middle; the lens under it is the active mode.
                Circle()
                    .strokeBorder(isListening ? Theme.accent : Color.white, lineWidth: 6)
                    .frame(width: ring, height: ring)
                    .allowsHitTesting(false)
                    .scaleEffect(isListening ? 1.08 : 1)
                    .animation(isListening ? .easeInOut(duration: 0.7).repeatForever(autoreverses: true) : .default, value: isListening)
            }
        }
        .frame(height: ring + 8)
        .onAppear { scrolled = mode }
        .onChange(of: scrolled) { _, new in if let new, new != mode { mode = new } }
        .onChange(of: mode) { _, new in if scrolled != new { withAnimation(Theme.Motion.standard) { scrolled = new } } }
        .sensoryFeedback(.selection, trigger: mode)
    }

    private var actionLabel: String {
        switch mode {
        case .photo: "Foto aufnehmen"
        case .barcode: "Barcode eintippen"
        case .voice: isListening ? "Aufnahme stoppen" : "Sprechen starten"
        case .search: "Suchen"
        }
    }

    private func lens(_ option: CaptureMode) -> some View {
        let active = option == mode
        // Every lens is a solid dot in its own colour – the active one sits inside the shutter ring.
        let fill = option == .photo ? Color.white : option.tint
        return Image(systemName: option == .voice && isListening && active ? "stop.fill" : option.symbol)
            .font(.system(size: active ? 26 : 24, weight: .heavy))
            .foregroundStyle(option == .photo ? Theme.cameraBackground : .white)
            .frame(width: item, height: item)
            .background(Circle().fill(fill))
            .shadow(color: .black.opacity(active ? 0 : 0.35), radius: 6, y: 2)
            .scaleEffect(active ? 1.06 : 0.86)
            .animation(Theme.Motion.standard, value: active)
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
