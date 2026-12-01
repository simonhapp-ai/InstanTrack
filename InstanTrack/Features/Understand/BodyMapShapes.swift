import SwiftUI
import InstanTrackKit

/// Vector geometry of the 2D athlete, in a 200 × 440 design space (x = 100 is the centre line).
/// Every outline is a closed Catmull-Rom curve through a few anchor points, so the figure stays
/// soft and organic; one half is drawn and mirrored. Pure data – no view state.
nonisolated enum AthleteGeometry {
    static let size = CGSize(width: 200, height: 440)

    // MARK: Curve helpers

    /// Smooth closed curve through the points (Catmull-Rom → cubic Bézier).
    static func smooth(_ points: [CGPoint], tension: CGFloat = 0.5) -> Path {
        var path = Path()
        guard points.count > 2 else { return path }
        let n = points.count
        path.move(to: points[0])
        for i in 0..<n {
            let p0 = points[(i - 1 + n) % n], p1 = points[i], p2 = points[(i + 1) % n], p3 = points[(i + 2) % n]
            let c1 = CGPoint(x: p1.x + (p2.x - p0.x) * tension / 3, y: p1.y + (p2.y - p0.y) * tension / 3)
            let c2 = CGPoint(x: p2.x - (p3.x - p1.x) * tension / 3, y: p2.y - (p3.y - p1.y) * tension / 3)
            path.addCurve(to: p2, control1: c1, control2: c2)
        }
        path.closeSubpath()
        return path
    }

    static func mirrored(_ points: [CGPoint]) -> [CGPoint] { points.map { CGPoint(x: size.width - $0.x, y: $0.y) } }

    /// The shape on the viewer's left plus its mirror image.
    static func pair(_ points: [CGPoint]) -> Path {
        var path = smooth(points)
        path.addPath(smooth(mirrored(points)))
        return path
    }

    static func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x, y: y) }

    // MARK: Silhouette

    static let head = Path(ellipseIn: CGRect(x: 84, y: 10, width: 32, height: 41))
    static let neck: [CGPoint] = [p(91, 44), p(90, 66), p(100, 70), p(110, 66), p(109, 44), p(100, 48)]
    static let torso: [CGPoint] = [
        p(100, 60), p(89, 62), p(76, 67), p(65, 74), p(62, 88), p(65, 104), p(67, 128), p(71, 156), p(70, 178),
        p(67, 198), p(73, 214), p(88, 223), p(100, 226), p(112, 223), p(127, 214), p(133, 198), p(130, 178),
        p(129, 156), p(133, 128), p(135, 104), p(138, 88), p(135, 74), p(124, 67), p(111, 62),
    ]
    static let shoulder: [CGPoint] = [p(66, 71), p(55, 73), p(47, 83), p(45, 97), p(50, 108), p(59, 104), p(66, 93), p(69, 80)]
    static let upperArm: [CGPoint] = [p(58, 98), p(47, 100), p(41, 117), p(40, 136), p(42, 151), p(51, 154), p(56, 140), p(59, 118)]
    static let forearm: [CGPoint] = [p(51, 149), p(41, 151), p(35, 166), p(31, 184), p(31, 198), p(39, 200), p(44, 185), p(49, 168), p(53, 157)]
    static let hand: [CGPoint] = [p(39, 197), p(30, 199), p(26, 211), p(27, 225), p(33, 232), p(39, 224), p(41, 210)]
    static let thigh: [CGPoint] = [p(72, 204), p(66, 230), p(66, 258), p(70, 282), p(76, 303), p(90, 305), p(96, 281), p(98, 250), p(99, 226), p(90, 218)]
    static let lowerLeg: [CGPoint] = [p(76, 298), p(72, 318), p(72, 342), p(76, 372), p(80, 399), p(90, 401), p(93, 372), p(94, 341), p(93, 315), p(90, 298)]
    static let foot: [CGPoint] = [p(80, 396), p(76, 410), p(74, 422), p(84, 429), p(95, 427), p(95, 410), p(90, 397)]

    /// All body parts (both halves). Filled together they form one soft silhouette.
    static let silhouetteParts: [Path] = {
        var parts = [head, smooth(neck), smooth(torso)]
        for part in [shoulder, upperArm, forearm, hand, thigh, lowerLeg, foot] { parts.append(pair(part)) }
        return parts
    }()

    // MARK: Muscle regions

    static func region(_ region: BodyMapRegion) -> Path { regions[region] ?? Path() }

    static let regions: [BodyMapRegion: Path] = {
        var r: [BodyMapRegion: Path] = [:]
        // Front
        r[.chest] = pair([p(99, 80), p(88, 77), p(76, 80), p(68, 87), p(66, 97), p(70, 108), p(80, 116), p(92, 118), p(99, 113)])
        r[.frontDelts] = pair([p(66, 75), p(56, 77), p(49, 87), p(47, 99), p(53, 104), p(61, 98), p(67, 88)])
        r[.biceps] = pair([p(56, 107), p(48, 109), p(44, 121), p(44, 136), p(48, 146), p(53, 140), p(56, 124)])
        r[.forearmsFront] = pair([p(49, 156), p(42, 158), p(37, 171), p(34, 186), p(37, 194), p(42, 186), p(47, 171)])
        var abs = Path()
        for (top, bottom, inset) in [(CGFloat(122), CGFloat(140), CGFloat(0)), (143, 161, 0.5), (164, 182, 1), (185, 206, 2.5)] {
            for left in [true, false] {
                let rect = left ? CGRect(x: 89 + inset, y: top, width: 9.5 - inset, height: bottom - top)
                                : CGRect(x: 101.5, y: top, width: 9.5 - inset, height: bottom - top)
                abs.addRoundedRect(in: rect, cornerSize: CGSize(width: 3.5, height: 3.5), style: .continuous)
            }
        }
        r[.abs] = abs
        r[.obliques] = pair([p(86, 122), p(78, 125), p(73, 141), p(73, 161), p(77, 179), p(84, 187), p(87, 170), p(87.5, 147)])
        var quads = pair([p(88, 226), p(78, 222), p(72, 236), p(70, 260), p(73, 283), p(80, 296), p(88, 291), p(92, 270), p(94, 246)])
        quads.addPath(pair([p(92, 268), p(88, 281), p(90, 295), p(96, 293), p(98, 280)]))
        r[.quads] = quads
        r[.adductors] = pair([p(98, 229), p(94.5, 237), p(94, 254), p(96.5, 262), p(99, 250)])
        r[.shins] = pair([p(80, 312), p(76, 326), p(77, 350), p(82, 371), p(86, 369), p(87, 344), p(86, 322)])
        // Back
        r[.traps] = smooth([p(100, 56), p(90, 62), p(77, 69), p(67, 77), p(80, 88), p(90, 103), p(100, 127), p(110, 103),
                            p(120, 88), p(133, 77), p(123, 69), p(110, 62)])
        r[.rearDelts] = r[.frontDelts]
        r[.lats] = pair([p(69, 98), p(65, 110), p(67, 129), p(72, 149), p(79, 164), p(86, 171), p(89, 157), p(88, 135), p(84, 115), p(77, 103)])
        r[.triceps] = pair([p(56, 104), p(48, 106), p(43, 120), p(43, 138), p(47, 148), p(53, 142), p(57, 124)])
        r[.forearmsBack] = r[.forearmsFront]
        r[.lowerBack] = pair([p(98.5, 146), p(93.5, 149), p(91.5, 168), p(92.5, 189), p(98.5, 194)])
        r[.glutes] = pair([p(98, 199), p(86, 197), p(74, 203), p(70, 217), p(74, 232), p(86, 239), p(98, 235), p(99, 216)])
        r[.hamstrings] = pair([p(96, 243), p(84, 241), p(74, 247), p(70, 265), p(74, 285), p(80, 297), p(90, 293), p(96, 273), p(98, 255)])
        var calves = pair([p(80, 307), p(74, 319), p(74, 341), p(80, 359), p(86, 351), p(86, 323)])
        calves.addPath(pair([p(88, 307), p(86, 323), p(87, 349), p(92, 363), p(96, 345), p(95, 319)]))
        r[.calves] = calves
        return r
    }()

    /// Fine anatomical lines inside regions (sternum, linea alba, hamstring split, spine).
    static func detailLines(_ side: BodyMapSide) -> Path {
        var path = Path()
        func line(_ a: CGPoint, _ b: CGPoint) { path.move(to: a); path.addLine(to: b) }
        switch side {
        case .front:
            line(p(100, 80), p(100, 116))
        case .back:
            line(p(100, 140), p(100, 200))
            line(p(85, 246), p(86, 292)); line(p(115, 246), p(114, 292))
        }
        return path
    }

    /// Centre of a region in design space (for generous hit-testing and focus).
    static func center(_ region: BodyMapRegion) -> CGPoint {
        let box = self.region(region).boundingRect
        return CGPoint(x: box.midX, y: box.midY)
    }

    /// Centre of the viewer-left half of a region (mirrored pairs span both halves).
    static func halfCenter(_ region: BodyMapRegion) -> CGPoint {
        let box = self.region(region).boundingRect
        let maxX = min(box.maxX, size.width / 2)
        return CGPoint(x: (box.minX + maxX) / 2, y: box.midY)
    }

    /// The tappable region at a design-space point: exact hit first, otherwise the nearest
    /// region centre within `tolerance` (small muscles get a ≥ 44 pt effective target).
    static func hit(_ point: CGPoint, side: BodyMapSide, tolerance: CGFloat) -> BodyMapRegion? {
        let candidates = BodyMapRegion.regions(on: side).filter { $0.muscleGroup != nil }
        if let exact = candidates.first(where: { region($0).contains(point) }) { return exact }
        // Nearest outline point of each half (regions are mirrored pairs).
        let scored = candidates.map { candidate -> (BodyMapRegion, CGFloat) in
            let box = region(candidate).boundingRect.insetBy(dx: -tolerance, dy: -tolerance)
            guard box.contains(point) else { return (candidate, .infinity) }
            let c = center(candidate)
            let dx = min(abs(point.x - c.x), abs(point.x - (size.width - c.x)))
            return (candidate, hypot(dx, point.y - c.y))
        }
        return scored.filter { $0.1.isFinite }.min { $0.1 < $1.1 }?.0
    }
}

/// Draws a design-space path scaled to fit the view (aspect preserved, centred).
struct DesignShape: Shape {
    let path: Path

    nonisolated func path(in rect: CGRect) -> Path {
        path.applying(AthleteGeometry.transform(fitting: rect))
    }
}

extension AthleteGeometry {
    nonisolated static func transform(fitting rect: CGRect) -> CGAffineTransform {
        let scale = min(rect.width / size.width, rect.height / size.height)
        let dx = rect.minX + (rect.width - size.width * scale) / 2
        let dy = rect.minY + (rect.height - size.height * scale) / 2
        return CGAffineTransform(translationX: dx, y: dy).scaledBy(x: scale, y: scale)
    }
}

/// One side of the athlete: silhouette, muscle regions, detail lines.
struct AthleteFigure: View {
    let side: BodyMapSide
    let color: (BodyMapRegion) -> Color
    let selected: MuscleGroup?

    var body: some View {
        ZStack {
            // Silhouette: outline drawn first, fill on top hides the inner seams.
            ForEach(Array(AthleteGeometry.silhouetteParts.enumerated()), id: \.offset) { _, part in
                DesignShape(path: part).stroke(Theme.bodyOutline, lineWidth: 3)
            }
            ForEach(Array(AthleteGeometry.silhouetteParts.enumerated()), id: \.offset) { _, part in
                DesignShape(path: part).fill(Theme.bodyBase)
            }
            ForEach(BodyMapRegion.regions(on: side), id: \.self) { region in
                let isSelected = region.muscleGroup != nil && region.muscleGroup == selected
                // Flat like the rest of the app: the selection is a solid fill with the darker edge, no glow.
                DesignShape(path: AthleteGeometry.region(region))
                    .fill(isSelected ? Theme.accent : color(region))
                    .overlay(DesignShape(path: AthleteGeometry.region(region))
                        .stroke(isSelected ? Theme.accentEdge : Theme.bodyOutline.opacity(0.55), lineWidth: isSelected ? 2.2 : 0.8))
            }
            DesignShape(path: AthleteGeometry.detailLines(side))
                .stroke(Theme.bodyOutline.opacity(0.7), style: StrokeStyle(lineWidth: 0.9, lineCap: .round))
        }
    }
}
