import SwiftUI
import InstanTrackKit

/// What the muscle colours mean. One component, two stories:
/// onboarding/profile shows strength tiers, "Verstehen" shows this week's volume.
enum BodyMapMode: Equatable {
    /// Values = effective sets this week → 0 / 1–5 / 6–10 / 10+ buckets.
    case weeklyVolume
    /// Values = strength tier intensity (0…1, see `StrengthTier`).
    case strengthProfile
}

/// The four ways to look at the athlete.
enum BodyMapViewpoint: String, CaseIterable, Identifiable {
    case front, back, upper, lower
    var id: String { rawValue }

    var title: String {
        switch self {
        case .front: "Vorne"
        case .back: "Hinten"
        case .upper: "Oben"
        case .lower: "Unten"
        }
    }
}

/// Native 2D vector body map. Vorne ↔ Hinten is a 3D card flip around the Y axis (also by
/// swiping across the figure); Oben/Unten zoom into the upper or lower body with a slight tilt
/// and keep a flip toggle. Regions map to `MuscleGroup` (left and right select the same group).
/// Reduce Motion replaces flips and tilts with cross-fades.
struct BodyMapView: View {
    let mode: BodyMapMode
    let values: [MuscleGroup: Double]
    @Binding var selected: MuscleGroup?
    var height: CGFloat = 380
    /// Where the figure starts (debug screenshots); the user changes it with the menu or a swipe.
    var initialViewpoint: BodyMapViewpoint = .front
    /// Content of the in-map bubble for a selected muscle (nil = no bubble).
    var insight: ((MuscleGroup) -> MuscleInsight?)? = nil
    /// "Genauere Daten" from the bubble's edit button.
    var onEdit: ((MuscleGroup) -> Void)? = nil

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var side: BodyMapSide = .front
    @State private var zoom: Zoom = .full
    /// Flip angle in degrees (0 = front, 180 = back); animated, and follows the finger while swiping.
    @State private var angle: Double = 0
    @State private var dragStart: Double?
    /// The bubble sits opposite the tapped half; the figure slides and turns towards it.
    @State private var bubbleOnTrailing = true
    @State private var focusPoint: CGPoint?
    @State private var focusGroup: MuscleGroup?

    enum Zoom { case full, upper, lower }

    var body: some View {
        VStack(spacing: 12) {
            viewpointMenu
            ZStack(alignment: .topTrailing) {
                GeometryReader { proxy in
                    let placement = placement(in: proxy.size)
                    ZStack {
                        figure(placement)
                        if let group = selected, let insight = insight?(group), placement.isFocused {
                            HStack {
                                if bubbleOnTrailing { Spacer(minLength: 0) }
                                MuscleInsightBubble(insight: insight, onEdit: onEdit.map { edit in { edit(group) } }) {
                                    withAnimation(Theme.Motion.focus) { selected = nil }
                                }
                                .frame(width: proxy.size.width * 0.58)
                                if !bubbleOnTrailing { Spacer(minLength: 0) }
                            }
                            .padding(.horizontal, 6)
                            .frame(maxHeight: .infinity)
                            .transition(bubbleTransition)
                            .id(group)
                        }
                    }
                }
                .frame(height: height)
                .frame(maxWidth: .infinity)
                .clipped()
                .contentShape(Rectangle())
                .gesture(swipe)
                if zoom != .full && !(selected != nil && insight != nil) {
                    Button { flip(to: side.flipped) } label: {
                        Label(side.flipped.displayName, systemImage: "arrow.triangle.2.circlepath")
                            .font(.caption.weight(.heavy)).padding(.horizontal, 4).frame(minHeight: 34)
                    }
                    .buttonStyle(.chunky(.neutral))
                    .padding(8)
                    .accessibilityLabel("Zur \(side.flipped == .front ? "Vorderseite" : "Rückseite") drehen")
                }
            }
            legend
        }
        .onChange(of: selected) { _, group in focus(on: group) }
        .sensoryFeedback(.selection, trigger: selected)
        .onAppear {
            guard initialViewpoint != .front else { return }
            var transaction = Transaction(); transaction.disablesAnimations = true
            withTransaction(transaction) { select(initialViewpoint) }
        }
    }

    // MARK: Figure

    /// Scale, offset and turn of the figure: the zoom state, or – with a bubble – a focus on
    /// the muscle, slid to the free side and turned slightly towards the bubble.
    struct Placement {
        var scale: CGFloat
        var offset: CGSize
        var tiltX: Double
        var tiltY: Double
        var isFocused: Bool
    }

    private func placement(in size: CGSize) -> Placement {
        if selected != nil, insight != nil, let point = focusPoint {
            let fit = AthleteGeometry.transform(fitting: CGRect(origin: .zero, size: size))
            let viewPoint = point.applying(fit)
            let scale: CGFloat = 1.5
            let center = CGPoint(x: size.width / 2, y: size.height / 2)
            let scaled = CGPoint(x: center.x + scale * (viewPoint.x - center.x), y: center.y + scale * (viewPoint.y - center.y))
            let target = CGPoint(x: size.width * (bubbleOnTrailing ? 0.24 : 0.76), y: size.height * 0.46)
            return Placement(scale: scale, offset: CGSize(width: target.x - scaled.x, height: target.y - scaled.y),
                             tiltX: 0, tiltY: reduceMotion ? 0 : (bubbleOnTrailing ? 5 : -5), isFocused: true)
        }
        return Placement(scale: zoomScale, offset: CGSize(width: 0, height: zoomOffset),
                         tiltX: reduceMotion ? 0 : zoomTilt, tiltY: 0, isFocused: false)
    }

    private func figure(_ placement: Placement) -> some View {
        FlipContainer(angle: angle, reduceMotion: reduceMotion) {
            AthleteFigure(side: .front, color: color, selected: selected)
                .overlay { tapLayer(.front) }
        } back: {
            AthleteFigure(side: .back, color: color, selected: selected)
                .overlay { tapLayer(.back) }
        }
        // New values (an edit, a finished workout, a sync) cross-fade instead of jumping.
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.35), value: values)
        .scaleEffect(placement.scale)
        .offset(placement.offset)
        .rotation3DEffect(.degrees(placement.tiltX), axis: (x: 1, y: 0, z: 0), perspective: 0.35)
        .rotation3DEffect(.degrees(placement.tiltY), axis: (x: 0, y: 1, z: 0), perspective: 0.35)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Körperkarte, \(side.displayName)")
        .accessibilityRepresentation {
            VStack {
                ForEach(BodyMapRegion.groups(on: side).sorted { $0.displayName < $1.displayName }) { group in
                    Button("\(group.displayName), \(valueText(group))") { selected = group }
                }
                Button("Ansicht drehen") { flip(to: side.flipped) }
            }
        }
    }

    /// Generous hit-testing in design space: exact region, else the nearest one within ~24 pt.
    private func tapLayer(_ layerSide: BodyMapSide) -> some View {
        GeometryReader { proxy in
            Color.clear
                .contentShape(Rectangle())
                .onTapGesture(coordinateSpace: .local) { location in
                    let rect = CGRect(origin: .zero, size: proxy.size)
                    let transform = AthleteGeometry.transform(fitting: rect)
                    let point = location.applying(transform.inverted())
                    let tolerance = 24 / max(transform.a * zoomScale, 0.1)
                    let region = AthleteGeometry.hit(point, side: layerSide, tolerance: tolerance)
                    let group = region?.muscleGroup
                    withAnimation(Theme.Motion.focus) {
                        if let region, let group, group != selected {
                            // Bubble opposite the tapped half; focus on that half of the muscle.
                            let tappedRight = point.x > AthleteGeometry.size.width / 2
                            let half = AthleteGeometry.halfCenter(region)
                            focusPoint = tappedRight ? CGPoint(x: AthleteGeometry.size.width - half.x, y: half.y) : half
                            focusGroup = group
                            bubbleOnTrailing = !tappedRight
                        }
                        selected = selected == group ? nil : group
                    }
                }
        }
    }

    private var swipe: some Gesture {
        DragGesture(minimumDistance: 12)
            .onChanged { value in
                guard abs(value.translation.width) > abs(value.translation.height), !reduceMotion else { return }
                if dragStart == nil { dragStart = angle }
                angle = (dragStart ?? 0) + Double(value.translation.width) * 0.6
            }
            .onEnded { value in
                defer { dragStart = nil }
                let horizontal = abs(value.translation.width) > abs(value.translation.height)
                guard horizontal, abs(value.translation.width) > 40 || abs(value.predictedEndTranslation.width) > 120 else {
                    withAnimation(reduceMotion ? nil : Theme.Motion.flip) { angle = restingAngle(for: side) }
                    return
                }
                flip(to: side.flipped, forward: value.translation.width >= 0)
            }
    }

    // MARK: Viewpoints

    private var viewpointMenu: some View {
        HStack(spacing: 6) {
            ForEach(BodyMapViewpoint.allCases) { viewpoint in
                let isOn = isActive(viewpoint)
                Button { select(viewpoint) } label: {
                    Text(viewpoint.title).font(.subheadline.weight(.heavy)).frame(maxWidth: .infinity, minHeight: 38)
                }
                .buttonStyle(.tile(selected: isOn, corner: 12))
                .accessibilityAddTraits(isOn ? .isSelected : [])
            }
        }
    }

    private func isActive(_ viewpoint: BodyMapViewpoint) -> Bool {
        switch viewpoint {
        case .front: zoom == .full && side == .front
        case .back: zoom == .full && side == .back
        case .upper: zoom == .upper
        case .lower: zoom == .lower
        }
    }

    private func select(_ viewpoint: BodyMapViewpoint) {
        switch viewpoint {
        case .front, .back:
            // Zoom out and turn in one movement (same curve), not two overlapping ones.
            withAnimation(reduceMotion ? .easeInOut(duration: 0.25) : Theme.Motion.flip) { zoom = .full }
            flip(to: viewpoint == .front ? .front : .back)
        case .upper: withAnimation(Theme.Motion.focus) { zoom = .upper }
        case .lower: withAnimation(Theme.Motion.focus) { zoom = .lower }
        }
    }

    /// The nearest resting angle (multiple of 180°) that shows `side`.
    private func restingAngle(for side: BodyMapSide) -> Double {
        let turns = (angle / 180).rounded()
        let showsBack = Int(turns).isMultiple(of: 2) == false
        return turns * 180 + ((showsBack == (side == .back)) ? 0 : 180)
    }

    private func flip(to target: BodyMapSide, forward: Bool = true) {
        guard target != side || angle != restingAngle(for: target) else { return }
        side = target
        if let selected, !BodyMapRegion.groups(on: target).contains(selected) {
            withAnimation(Theme.Motion.focus) { self.selected = nil }
        } else if let selected, let region = BodyMapRegion.regions(on: target).first(where: { $0.muscleGroup == selected }) {
            // Same group on the other side (shoulders, calves): keep the bubble, refocus.
            let half = AthleteGeometry.halfCenter(region)
            withAnimation(reduceMotion ? .easeInOut(duration: 0.25) : Theme.Motion.flip) {
                focusPoint = bubbleOnTrailing ? half : CGPoint(x: AthleteGeometry.size.width - half.x, y: half.y)
            }
        }
        let base = (angle / 180).rounded() * 180
        let showsBack = Int((base / 180)).isMultiple(of: 2) == false
        let needsTurn = showsBack != (target == .back)
        let goal = needsTurn ? base + (forward ? 180 : -180) : base
        withAnimation(reduceMotion ? .easeInOut(duration: 0.25) : Theme.Motion.flip) { angle = goal }
    }

    /// A selected group the current view doesn't show: flip to it; with a bubble, focus on it
    /// (chips alternate the bubble side so the figure moves both ways).
    private func focus(on group: MuscleGroup?) {
        guard let group else {
            focusPoint = nil
            focusGroup = nil
            return
        }
        let preferred = BodyMapRegion.preferredSide(for: group)
        if !BodyMapRegion.groups(on: side).contains(group) { flip(to: preferred) }
        if insight == nil {
            if mode == .weeklyVolume {
                withAnimation(Theme.Motion.focus) { zoom = BodyMapRegion.isUpperBody(group) ? .upper : .lower }
            }
            return
        }
        guard focusGroup != group,
              let region = BodyMapRegion.regions(on: side).first(where: { $0.muscleGroup == group }) else { return }
        withAnimation(Theme.Motion.focus) {
            bubbleOnTrailing.toggle()
            let half = AthleteGeometry.halfCenter(region)
            focusPoint = bubbleOnTrailing ? half : CGPoint(x: AthleteGeometry.size.width - half.x, y: half.y)
            focusGroup = group
        }
    }

    private var zoomScale: CGFloat {
        switch zoom {
        case .full: 1
        case .upper: 1.75
        case .lower: 1.55
        }
    }

    private var zoomOffset: CGFloat {
        switch zoom {
        case .full: 0
        case .upper: height * 0.3
        case .lower: -height * 0.3
        }
    }

    private var zoomTilt: Double {
        switch zoom {
        case .full: 0
        case .upper: 4
        case .lower: -4
        }
    }

    /// The figure moves first, then the bubble grows out of the side it sits on; an old bubble
    /// fades out quickly so two bubbles never overlap. Reduce Motion: cross-fade only.
    private var bubbleTransition: AnyTransition {
        guard !reduceMotion else { return .opacity }
        return .asymmetric(
            insertion: .scale(scale: 0.92, anchor: bubbleOnTrailing ? .leading : .trailing)
                .combined(with: .opacity)
                .animation(Theme.Motion.standard.delay(0.12)),
            removal: .opacity.animation(.easeOut(duration: 0.12))
        )
    }

    // MARK: Colours + legend

    private func color(_ region: BodyMapRegion) -> Color {
        guard let group = region.muscleGroup else { return Theme.inactiveMuscle }
        let intensity: Double = switch mode {
        case .weeklyVolume: VolumeBucket(sets: values[group] ?? 0).intensity
        case .strengthProfile: values[group] ?? 0
        }
        return intensity > 0 ? Theme.accent.opacity(0.22 + 0.78 * intensity) : Theme.inactiveMuscle
    }

    private func valueText(_ group: MuscleGroup) -> String {
        let value = values[group] ?? 0
        switch mode {
        case .weeklyVolume: return "\(Int(value.rounded())) Sätze diese Woche"
        case .strengthProfile: return StrengthTier.allCases.min { abs($0.intensity - value) < abs($1.intensity - value) }?.label ?? ""
        }
    }

    private var legend: some View {
        let items: [(String, Double)] = switch mode {
        case .weeklyVolume: VolumeBucket.allCases.map { ($0.label, $0.intensity) }
        case .strengthProfile: StrengthTier.allCases.map { ($0.label, $0.intensity) }
        }
        return HStack(spacing: 10) {
            ForEach(items, id: \.0) { label, intensity in
                HStack(spacing: 4) {
                    Circle().fill(intensity > 0 ? Theme.accent.opacity(0.22 + 0.78 * intensity) : Theme.inactiveMuscle)
                        .overlay(Circle().strokeBorder(Theme.bodyOutline.opacity(0.6), lineWidth: 0.8))
                        .frame(width: 11, height: 11)
                    Text(label).font(.caption2.weight(.bold)).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.8)
                }
            }
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }
}

/// Front and back layers on one card. The visible layer switches exactly at 90° of the
/// animated angle; the back layer is pre-turned so it never shows mirrored.
struct FlipContainer<Front: View, Back: View>: View, Animatable {
    var angle: Double
    let reduceMotion: Bool
    let front: Front
    let back: Back

    init(angle: Double, reduceMotion: Bool, @ViewBuilder front: () -> Front, @ViewBuilder back: () -> Back) {
        self.angle = angle
        self.reduceMotion = reduceMotion
        self.front = front()
        self.back = back()
    }

    var animatableData: Double {
        get { angle }
        set { angle = newValue }
    }

    var body: some View {
        let normalized = (angle.truncatingRemainder(dividingBy: 360) + 360).truncatingRemainder(dividingBy: 360)
        let showsFront = normalized < 90 || normalized > 270
        let backness = (1 - cos(normalized * .pi / 180)) / 2   // 0 = front, 1 = back
        ZStack {
            front
                .opacity(reduceMotion ? 1 - backness : (showsFront ? 1 : 0))
                .allowsHitTesting(showsFront)
            back
                .rotation3DEffect(.degrees(reduceMotion ? 0 : 180), axis: (x: 0, y: 1, z: 0))
                .opacity(reduceMotion ? backness : (showsFront ? 0 : 1))
                .allowsHitTesting(!showsFront)
        }
        .rotation3DEffect(.degrees(reduceMotion ? 0 : angle), axis: (x: 0, y: 1, z: 0), perspective: 0.45)
    }
}
