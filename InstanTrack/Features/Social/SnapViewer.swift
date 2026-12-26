import SwiftUI
import InstanTrackKit

/// The new check-ins of one chat, one big card after the other (Snapchat-like). A tap anywhere goes on, after the last one the
/// chat opens. The cross or swiping down stops: what was not shown yet stays new.
struct SnapViewer: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let snaps: [ChatMessage]
    let partner: ChatPartner
    /// After the last card: puts the chat below it. The viewer closes itself.
    let finish: () -> Void
    @State private var isLeaving = false
    @State private var index = 0
    @State private var drag: CGFloat = 0

    private var snap: ChatMessage { snaps[min(index, snaps.count - 1)] }
    private var isLast: Bool { index >= snaps.count - 1 }
    private var sender: Friend? { model.sender(of: snap) }

    var body: some View {
        SnapCard(message: snap, senderName: sender?.firstName ?? partner.name, nextTitle: nextTitle, next: advance)
            .id(snap.id)
            .transition(reduceMotion ? .opacity : .asymmetric(insertion: .scale(scale: 0.92).combined(with: .opacity), removal: .opacity))
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .overlay(alignment: .top) { header }
            .contentShape(Rectangle())
            .onTapGesture(perform: advance)
            .offset(y: drag)
            .background(Color.black.ignoresSafeArea())
            .opacity(isLeaving ? 0 : 1)
            .presentationBackground(.clear)
            .simultaneousGesture(
                DragGesture(minimumDistance: 24)
                    .onChanged { drag = max(0, $0.translation.height) }
                    .onEnded { value in
                        if value.translation.height > 120 { dismiss() } else { withAnimation(Theme.Motion.standard) { drag = 0 } }
                    }
            )
            .sensoryFeedback(.impact(weight: .light), trigger: index)
            .onAppear { model.open(snap.id) }
            .onChange(of: index) { model.open(snap.id) }
    }

    private var nextTitle: String { isLast ? "Weiter zum Chat" : "Weiter" }

    private func advance() {
        guard !isLeaving else { return }
        guard isLast else { return withAnimation(Theme.Motion.standard) { index += 1 } }
        finish()
        // Fades quickly instead of sliding down: while a cover slides, the chat's back key is visible but swallows taps.
        withAnimation(.easeOut(duration: 0.18)) { isLeaving = true } completion: {
            var quietly = Transaction()
            quietly.disablesAnimations = true
            withTransaction(quietly) { dismiss() }
        }
    }

    private var header: some View {
        VStack(spacing: 10) {
            if snaps.count > 1 {
                HStack(spacing: 4) {
                    ForEach(snaps.indices, id: \.self) { position in
                        // A dark bed, so they stay visible on a bright photo.
                        Capsule().fill(.black.opacity(0.4)).frame(height: 6)
                            .overlay { Capsule().fill(.white.opacity(position <= index ? 1 : 0.35)).padding(1) }
                    }
                }
                .accessibilityElement()
                .accessibilityLabel("Check-in \(index + 1) von \(snaps.count)")
            }
            HStack(spacing: 10) {
                HStack(spacing: 10) {
                    if let sender { Avatar(friend: sender, size: 36) }
                    VStack(alignment: .leading, spacing: 0) {
                        Text(sender?.name ?? partner.name).font(.subheadline.weight(.heavy)).lineLimit(1)
                        Text(subtitle).font(.caption.weight(.semibold)).opacity(0.85).lineLimit(1)
                    }
                }
                .padding(.leading, 6).padding(.trailing, 16).padding(.vertical, 6)
                .background(Capsule().fill(.black.opacity(0.5)))
                .accessibilityElement(children: .combine)
                Spacer(minLength: 0)
                Button { dismiss() } label: {
                    Image(systemName: "xmark").font(.headline.weight(.heavy))
                        .frame(width: 44, height: 44)
                        .background(Circle().fill(.black.opacity(0.5)))
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Schließen")
            }
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 14).padding(.top, 8)
    }

    private var subtitle: String {
        let time = snap.date.formatted(.relative(presentation: .named))
        if case .group(let group) = partner { return "\(group.name) · \(time)" }
        return time
    }
}

/// One card: the food in its own world on top (photo, or a plate), the numbers below.
struct SnapCard: View {
    let message: ChatMessage
    let senderName: String
    let nextTitle: String
    let next: () -> Void
    @State private var photo: UIImage?

    var body: some View {
        switch message.kind {
        case .checkIn(let snapshot): checkIn(snapshot)
        case .goalReached, .text, .reacted: GoalSnap(name: senderName, nextTitle: nextTitle, next: next)
        }
    }

    private func checkIn(_ snapshot: CheckInSnapshot) -> some View {
        let look = SnapLook(snapshot.style)
        let picture = photo ?? PhotoStore.thumbnail(snapshot.photoFile)
        return VStack(spacing: 0) {
            ZStack {
                if let picture {
                    // A little further down than the stage: it also shows behind the panel's round corners.
                    PhotoStage(photo: picture).padding(.bottom, -28)
                } else {
                    PlateStage(snapshot: snapshot, look: look).padding(.top, 78).padding(.bottom, 58)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .overlay(alignment: .bottomLeading) {
                Label("\(snapshot.slot.title) · \(look.verb)", systemImage: look.symbol)
                    .font(.subheadline.weight(.heavy)).foregroundStyle(.white)
                    .padding(.horizontal, 14).padding(.vertical, 8)
                    .background(Capsule().fill(look.color.edge(0.35)))
                    .padding(16)
            }
            SnapPanel(snapshot: snapshot, nextTitle: nextTitle, next: next)
        }
        .background((picture == nil ? look.color : Color.black).ignoresSafeArea())
        // The chat's small copy is there at once, the sharp one a moment later.
        .task { photo = PhotoStore.image(snapshot.photoFile) }
    }
}

/// Each way of capturing has its own world – the same colour as its lens on the camera.
struct SnapLook {
    let style: CaptureOrigin

    init(_ style: CaptureOrigin) { self.style = style }

    var mode: CaptureMode {
        switch style {
        case .photo: .photo
        case .barcode: .barcode
        case .voice: .voice
        case .search, .manual: .search
        }
    }

    var color: Color {
        switch style {
        // White text on it: a deeper pink, turquoise and gold than on the keys.
        case .photo, .manual: Theme.accentEdge
        case .barcode: Theme.tealEdge
        case .voice: Theme.fat
        case .search: Theme.goldEdge
        }
    }

    var symbol: String { style == .manual ? "fork.knife" : mode.symbol }

    var verb: String {
        switch style {
        case .photo: "fotografiert"
        case .barcode: "gescannt"
        case .voice: "eingesprochen"
        case .search: "ausgesucht"
        case .manual: "eingetragen"
        }
    }
}

/// The photo fills the stage; a wide one is shown whole instead of cutting half of it away.
private struct PhotoStage: View {
    let photo: UIImage

    var body: some View {
        GeometryReader { proxy in
            let isWide = photo.size.width > photo.size.height * 1.1
            Image(uiImage: photo).resizable()
                .aspectRatio(contentMode: isWide ? .fit : .fill)
                // Below the name instead of behind it.
                .padding(.top, isWide ? 90 : 0)
                .frame(width: proxy.size.width, height: proxy.size.height)
                .clipped()
        }
        .ignoresSafeArea(edges: .top)
        .accessibilityLabel("Foto vom Essen")
    }
}

/// All foods together on one plate, dropped on one after the other. Around it a hint at how they were captured: a speech
/// bubble with sound waves, a barcode in the scanner's frame, a magnifying glass. Only flat shapes with one clean lower edge.
private struct PlateStage: View {
    let snapshot: CheckInSnapshot
    let look: SnapLook
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isServed = false

    private struct Food { var emoji: String; var name: String; var weight: Double? }

    private var foods: [Food] {
        if let items = snapshot.items, !items.isEmpty { return items.map { Food(emoji: $0.emoji, name: $0.name, weight: $0.kcal) } }
        // Older app versions only sent the emojis.
        return snapshot.emojis.map { Food(emoji: String($0), name: snapshot.title, weight: nil) }
    }

    private var dark: Color { look.color.edge(0.45) }

    var body: some View {
        GeometryReader { proxy in
            // The magnifying glass has a rim around the plate and needs room for its handle.
            let side = min(proxy.size.width * 0.72, proxy.size.height * (look.style == .search ? 0.86 : 0.94))
            ZStack {
                backdrop(side: side, width: proxy.size.width)
                plate(side: side)
            }
            .position(x: proxy.size.width / 2, y: proxy.size.height / 2)
        }
        .onAppear { isServed = true }
        .accessibilityHidden(true)
    }

    private func plate(side: CGFloat) -> some View {
        let spots = PlateLayout.spots(weights: foods.map(\.weight))
        // Spoken food lies on a speech bubble: plate and tail are one shape, so there is no seam.
        let outline = PlateShape(hasTail: look.style == .voice)
        return ZStack {
            outline.fill(Color(white: 0.74)).offset(y: side * 0.035)
            outline.fill(.white)
            // The well: a darker crescent on top makes it deep.
            Circle().fill(Color(white: 0.86))
                .overlay { Circle().fill(Color(white: 0.95)).offset(y: side * 0.018) }
                .clipShape(Circle())
                .padding(side * 0.09)
            ForEach(Array(zip(foods, spots).enumerated()), id: \.offset) { index, entry in
                let (food, spot) = entry
                let shown = isServed || reduceMotion
                FoodIcon(emoji: food.emoji, name: food.name, size: side * spot.size * 0.9, scalesWithText: false)
                    .rotationEffect(.degrees(spot.tilt))
                    .offset(x: side * spot.x, y: side * spot.y - (shown ? 0 : side * 0.5))
                    .scaleEffect(shown ? 1 : 1.4)
                    .opacity(shown ? 1 : 0)
                    .animation(reduceMotion ? nil : Theme.Motion.standard.delay(0.12 + Double(index) * 0.09), value: isServed)
            }
            if let more = snapshot.moreItems {
                Text("+\(more)").font(.headline.weight(.heavy)).foregroundStyle(.white)
                    .padding(.horizontal, 12).frame(height: 34).background(Capsule().fill(dark))
                    .offset(x: side * 0.36, y: -side * 0.36)
            }
        }
        .frame(width: side, height: side)
    }

    @ViewBuilder
    private func backdrop(side: CGFloat, width: CGFloat) -> some View {
        switch look.style {
        case .voice:
            HStack(spacing: 0) {
                wave(side: side).scaleEffect(x: -1)
                Color.clear.frame(width: side + 20)
                wave(side: side)
            }
            .frame(width: width)
        case .barcode:
            ZStack {
                BarcodeStripes().fill(.white.opacity(0.22)).padding(.vertical, side * 0.1).padding(.horizontal, 18)
                ScanFrame().stroke(.white, style: StrokeStyle(lineWidth: 5, lineCap: .round, lineJoin: .round))
                Capsule().fill(Theme.negative).frame(height: 5).padding(.horizontal, 12)
                    .offset(y: isServed && !reduceMotion ? side * 0.36 : -side * 0.36)
                    .animation(reduceMotion ? nil : .easeInOut(duration: 1.6).repeatForever(autoreverses: true), value: isServed)
            }
            .frame(width: width - 32, height: side * 1.04)
        case .search:
            let rim = side * 1.13
            ZStack {
                // Rim and handle with the same lower edge as the plate.
                ForEach([true, false], id: \.self) { isEdge in
                    let color = isEdge ? look.color.edge(0.62) : dark
                    ZStack {
                        RoundedRectangle(cornerRadius: side * 0.05, style: .continuous).fill(color)
                            .frame(width: side * 0.15, height: side * 0.46)
                            .offset(y: rim / 2 + side * 0.2).rotationEffect(.degrees(-45))
                        Circle().fill(color).frame(width: rim, height: rim)
                    }
                    .offset(y: isEdge ? side * 0.035 : 0)
                }
            }
        case .photo, .manual:
            Circle().fill(.white.opacity(0.14)).frame(width: side * 1.16, height: side * 1.16)
        }
    }

    /// Three bars on each side of the plate, getting smaller outwards.
    private func wave(side: CGFloat) -> some View {
        HStack(spacing: 7) {
            ForEach(Array([0.42, 0.27, 0.13].enumerated()), id: \.offset) { index, height in
                Capsule().fill(.white.opacity(0.4)).frame(width: 7, height: side * height)
                    .scaleEffect(y: isServed || reduceMotion ? 1 : 0.2)
                    .animation(reduceMotion ? nil : .spring(response: 0.4, dampingFraction: 0.5).delay(0.1 + Double(index) * 0.08), value: isServed)
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity)
    }
}

/// A round plate; with a tail it is a speech bubble. One outline, the tip slightly rounded.
nonisolated private struct PlateShape: Shape {
    let hasTail: Bool

    func path(in rect: CGRect) -> Path {
        let radius = min(rect.width, rect.height) / 2, center = CGPoint(x: rect.midX, y: rect.midY)
        guard hasTail else { return Path(ellipseIn: CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2)) }
        func point(_ degrees: Double, _ distance: CGFloat) -> CGPoint {
            CGPoint(x: center.x + cos(degrees * .pi / 180) * radius * distance, y: center.y + sin(degrees * .pi / 180) * radius * distance)
        }
        // Clockwise from the left root of the tail, all around, to its lower root; then out to the tip and back.
        var path = Path()
        path.addArc(center: center, radius: radius, startAngle: .degrees(154), endAngle: .degrees(114 + 360), clockwise: false)
        path.addArc(tangent1End: point(137, 1.36), tangent2End: point(154, 1), radius: radius * 0.05)
        path.closeSubpath()
        return path
    }
}

/// The four corners of the scanner.
nonisolated private struct ScanFrame: Shape {
    func path(in rect: CGRect) -> Path {
        let arm = min(rect.width, rect.height) * 0.13, radius: CGFloat = 16
        var path = Path()
        for (x, y, dx, dy) in [(rect.minX, rect.minY, 1.0, 1.0), (rect.maxX, rect.minY, -1, 1), (rect.maxX, rect.maxY, -1, -1), (rect.minX, rect.maxY, 1, -1)] {
            path.move(to: CGPoint(x: x, y: y + dy * arm))
            path.addArc(tangent1End: CGPoint(x: x, y: y), tangent2End: CGPoint(x: x + dx * arm, y: y), radius: radius)
            path.addLine(to: CGPoint(x: x + dx * arm, y: y))
        }
        return path
    }
}

nonisolated private struct BarcodeStripes: Shape {
    private static let pattern: [CGFloat] = [3, 2, 1, 2, 1, 3, 2, 1, 4, 2, 1, 1, 3, 2, 1, 3, 2, 2, 1, 1, 4, 2, 2, 1, 1, 3, 3, 1, 1, 2, 2, 1, 4, 2, 1, 2, 3]

    func path(in rect: CGRect) -> Path {
        var path = Path()
        // Whole points, so every edge is sharp.
        let unit = (rect.width / Self.pattern.reduce(0, +) * 3).rounded(.down) / 3
        var x = (rect.midX - unit * Self.pattern.reduce(0, +) / 2).rounded()
        for (index, width) in Self.pattern.enumerated() {
            if index.isMultiple(of: 2) { path.addRect(CGRect(x: x, y: rect.minY, width: width * unit, height: rect.height)) }
            x += width * unit
        }
        return path
    }
}

/// What it was exactly: every food with its amount, then the sum.
private struct SnapPanel: View {
    let snapshot: CheckInSnapshot
    let nextTitle: String
    let next: () -> Void

    private var items: [CheckInSnapshot.Item] { snapshot.items ?? [] }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if items.isEmpty {
                Text(snapshot.title).font(.headline.weight(.heavy)).lineLimit(2)
            } else {
                // Up to four below each other, more side by side: everything fits without scrolling.
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 14), count: items.count > 4 ? 2 : 1), alignment: .leading, spacing: 10) {
                    ForEach(Array(items.enumerated()), id: \.offset) { _, item in row(item) }
                }
            }
            Rectangle().fill(Theme.border).frame(height: 1.5)
            EnergySplitView(snapshot)
            SnapNextKey(title: nextTitle, palette: .primary, next: next)
        }
        .padding(.horizontal, 20).padding(.top, 18)
        .background {
            UnevenRoundedRectangle(topLeadingRadius: 28, topTrailingRadius: 28, style: .continuous).fill(Theme.cardBackground)
                .ignoresSafeArea(edges: .bottom)
        }
    }

    private func row(_ item: CheckInSnapshot.Item) -> some View {
        HStack(spacing: 8) {
            FoodIcon(emoji: item.emoji, name: item.name, size: 20).frame(width: 28)
            VStack(alignment: .leading, spacing: 0) {
                Text(item.name).font(.subheadline.weight(.bold)).lineLimit(1)
                Text(item.amount).font(.caption).foregroundStyle(.secondary)
            }
            Spacer(minLength: 2)
            Text(item.kcal.map(\.kcalText) ?? "?").font(.subheadline.weight(.heavy)).monospacedDigit()
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(item.name), \(item.amount), \(item.kcal.map { "\($0.kcalText) Kilokalorien" } ?? "Kalorien unbekannt")")
    }
}

/// A tap anywhere goes on; the key shows it.
private struct SnapNextKey: View {
    let title: String
    let palette: ChunkyPalette
    let next: () -> Void

    var body: some View {
        Button(action: next) {
            HStack(spacing: 8) {
                Text(title)
                Image(systemName: "arrow.right").font(.subheadline.weight(.black))
            }
        }
        .buttonStyle(.chunky(palette, size: .large))
        .padding(.bottom, 4)
    }
}

/// "Tagesziel geschafft" as its own card.
private struct GoalSnap: View {
    let name: String
    let nextTitle: String
    let next: () -> Void
    @State private var progress = 0.0

    var body: some View {
        VStack(spacing: 28) {
            Spacer()
            ZStack {
                Circle().stroke(.white.opacity(0.3), lineWidth: 22)
                Circle().trim(from: 0, to: progress)
                    .stroke(.white, style: StrokeStyle(lineWidth: 22, lineCap: .round)).rotationEffect(.degrees(-90))
                Image(systemName: "checkmark").font(.system(size: 92, weight: .black)).foregroundStyle(.white)
            }
            .frame(width: 230, height: 230)
            VStack(spacing: 8) {
                Text("\(name) hat das\nTagesziel geschafft!").font(.largeTitle.weight(.heavy))
                Text("Kalorien im Rahmen, genug Eiweiß.").font(.headline)
            }
            .multilineTextAlignment(.center)
            Spacer()
            SnapNextKey(title: nextTitle, palette: ChunkyPalette(face: .white, edge: Color(white: 0.78), label: Theme.tealEdge), next: next)
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 24)
        .frame(maxWidth: .infinity)
        .background(Theme.tealEdge.ignoresSafeArea())
        .onAppear { withAnimation(.spring(response: 0.9, dampingFraction: 0.9).delay(0.15)) { progress = 1 } }
    }
}
