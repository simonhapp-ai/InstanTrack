import SwiftUI

/// The two trophies of the app, drawn by hand instead of a system symbol: a solid body behind the face (two darker steps),
/// a shaded and a lit side, an inner layer with its own shadow and a highlight. Steps of flat colours, no gradients.
/// Both are drawn on a 100 × 100 field and scale to any size.
struct Flame3D: View {
    var size: CGFloat = 24
    /// Grey while today is still open.
    var lit = true

    private struct Palette { let depth, side, shade, face, light, innerShade, inner, core: Color }

    private static let warm = Palette(depth: Color(red: 0.62, green: 0.10, blue: 0.10), side: Color(red: 0.83, green: 0.20, blue: 0.08),
                                      shade: Color(red: 0.95, green: 0.33, blue: 0.07), face: Color(red: 1.0, green: 0.47, blue: 0.10),
                                      light: Color(red: 1.0, green: 0.63, blue: 0.25), innerShade: Color(red: 0.93, green: 0.36, blue: 0.04),
                                      inner: Color(red: 1.0, green: 0.76, blue: 0.13), core: Color(red: 1.0, green: 0.95, blue: 0.66))
    private static let grey = Palette(depth: Theme.dynamic(light: (0.56, 0.56, 0.59), dark: (0.20, 0.20, 0.22)),
                                      side: Theme.dynamic(light: (0.64, 0.64, 0.67), dark: (0.27, 0.27, 0.30)),
                                      shade: Theme.dynamic(light: (0.72, 0.72, 0.75), dark: (0.36, 0.36, 0.39)),
                                      face: Theme.dynamic(light: (0.79, 0.79, 0.82), dark: (0.44, 0.44, 0.48)),
                                      light: Theme.dynamic(light: (0.88, 0.88, 0.90), dark: (0.55, 0.55, 0.59)),
                                      innerShade: Theme.dynamic(light: (0.68, 0.68, 0.71), dark: (0.33, 0.33, 0.36)),
                                      inner: Theme.dynamic(light: (0.90, 0.90, 0.92), dark: (0.60, 0.60, 0.64)),
                                      core: Theme.dynamic(light: (0.98, 0.98, 0.99), dark: (0.74, 0.74, 0.78)))

    var body: some View {
        let colors = lit ? Self.warm : Self.grey
        Canvas { context, canvas in
            context.scaleBy(x: canvas.width / 100, y: canvas.height / 100)
            context.body(Self.outer, depth: colors.depth, side: colors.side, drop: 9)
            context.solid(Self.outer, colors.face)
            context.drawLayer { layer in
                layer.clip(to: Self.outer)
                // Right side in the shade, left rim in the light.
                layer.fill(Self.outer.subtracting(Self.outer.offsetBy(dx: -11, dy: -5)), with: .color(colors.shade))
                layer.fill(Self.outer.subtracting(Self.outer.offsetBy(dx: 6, dy: 4)), with: .color(colors.light))
            }
            context.solid(Self.inner.offsetBy(dx: 2, dy: -4), colors.innerShade)
            context.solid(Self.inner, colors.inner)
            context.solid(Self.core, colors.core)
            context.fill(Path(ellipseIn: CGRect(x: 0, y: 0, width: 6, height: 15)).applying(.init(rotationAngle: 0.28)).offsetBy(dx: 25, dy: 49), with: .color(.white.opacity(lit ? 0.75 : 0.35)))
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }

    private static let outer = Path { p in
        p.move(to: CGPoint(x: 50, y: 88))
        p.addCurve(to: CGPoint(x: 14, y: 54), control1: CGPoint(x: 28, y: 88), control2: CGPoint(x: 14, y: 73))
        p.addCurve(to: CGPoint(x: 27, y: 25), control1: CGPoint(x: 14, y: 41), control2: CGPoint(x: 21, y: 33))
        p.addCurve(to: CGPoint(x: 37, y: 37), control1: CGPoint(x: 28, y: 32), control2: CGPoint(x: 32, y: 36))
        p.addCurve(to: CGPoint(x: 58, y: 4), control1: CGPoint(x: 37, y: 23), control2: CGPoint(x: 44, y: 10))
        p.addCurve(to: CGPoint(x: 71, y: 28), control1: CGPoint(x: 57, y: 14), control2: CGPoint(x: 63, y: 21))
        p.addCurve(to: CGPoint(x: 86, y: 56), control1: CGPoint(x: 80, y: 36), control2: CGPoint(x: 86, y: 44))
        p.addCurve(to: CGPoint(x: 50, y: 88), control1: CGPoint(x: 86, y: 74), control2: CGPoint(x: 72, y: 88))
        p.closeSubpath()
    }
    private static let inner = Path { p in
        p.move(to: CGPoint(x: 50, y: 84))
        p.addCurve(to: CGPoint(x: 30, y: 64), control1: CGPoint(x: 38, y: 84), control2: CGPoint(x: 30, y: 75))
        p.addCurve(to: CGPoint(x: 40, y: 47), control1: CGPoint(x: 30, y: 56), control2: CGPoint(x: 36, y: 52))
        p.addCurve(to: CGPoint(x: 47, y: 53), control1: CGPoint(x: 41, y: 51), control2: CGPoint(x: 44, y: 53))
        p.addCurve(to: CGPoint(x: 57, y: 34), control1: CGPoint(x: 47, y: 45), control2: CGPoint(x: 51, y: 38))
        p.addCurve(to: CGPoint(x: 71, y: 64), control1: CGPoint(x: 58, y: 45), control2: CGPoint(x: 71, y: 50))
        p.addCurve(to: CGPoint(x: 50, y: 84), control1: CGPoint(x: 71, y: 76), control2: CGPoint(x: 62, y: 84))
        p.closeSubpath()
    }
    private static let core = Path { p in
        p.move(to: CGPoint(x: 50, y: 81))
        p.addCurve(to: CGPoint(x: 39, y: 70), control1: CGPoint(x: 43, y: 81), control2: CGPoint(x: 39, y: 76))
        p.addCurve(to: CGPoint(x: 52, y: 54), control1: CGPoint(x: 39, y: 63), control2: CGPoint(x: 49, y: 61))
        p.addCurve(to: CGPoint(x: 62, y: 70), control1: CGPoint(x: 55, y: 61), control2: CGPoint(x: 62, y: 63))
        p.addCurve(to: CGPoint(x: 50, y: 81), control1: CGPoint(x: 62, y: 76), control2: CGPoint(x: 57, y: 81))
        p.closeSubpath()
    }
}

/// A golden cup on a base – the longest streak.
struct Trophy3D: View {
    var size: CGFloat = 24

    private static let depth = Color(red: 0.60, green: 0.33, blue: 0.02), side = Color(red: 0.80, green: 0.49, blue: 0.02)
    private static let shade = Color(red: 0.95, green: 0.64, blue: 0.03), face = Color(red: 1.0, green: 0.78, blue: 0.12)
    private static let light = Color(red: 1.0, green: 0.90, blue: 0.47), star = Color(red: 1.0, green: 0.97, blue: 0.80)

    var body: some View {
        Canvas { context, canvas in
            context.scaleBy(x: canvas.width / 100, y: canvas.height / 100)
            for part in [Self.handles, Self.stem, Self.base, Self.cup] { context.body(part, depth: Self.depth, side: Self.side, drop: 8) }
            context.solid(Self.handles, Self.shade)
            context.solid(Self.stem, Self.shade)
            context.solid(Self.base, Self.face)
            context.fill(Path(roundedRect: CGRect(x: 32, y: 77, width: 22, height: 4), cornerRadius: 2), with: .color(Self.light))
            // The cup throws a shadow on the stem.
            context.fill(Path(CGRect(x: 43, y: 57, width: 14, height: 5)), with: .color(Self.side))
            context.solid(Self.cup, Self.face)
            context.drawLayer { layer in
                layer.clip(to: Self.cup)
                layer.fill(Self.cup.subtracting(Self.cup.offsetBy(dx: -13, dy: -3)), with: .color(Self.shade))
                layer.fill(Self.cup.subtracting(Self.cup.offsetBy(dx: 7, dy: 2)), with: .color(Self.light))
            }
            context.solid(Self.rim, Self.light)
            context.fill(Path(roundedRect: CGRect(x: 28, y: 9.5, width: 44, height: 4.5), cornerRadius: 2.2), with: .color(Self.side))
            context.solid(Self.starShape.offsetBy(dx: 0, dy: 3), Self.side)
            context.solid(Self.starShape, Self.star)
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }

    private static let cup = Path { p in
        p.move(to: CGPoint(x: 25, y: 11))
        p.addLine(to: CGPoint(x: 75, y: 11))
        p.addCurve(to: CGPoint(x: 50, y: 59), control1: CGPoint(x: 76, y: 38), control2: CGPoint(x: 69, y: 59))
        p.addCurve(to: CGPoint(x: 25, y: 11), control1: CGPoint(x: 31, y: 59), control2: CGPoint(x: 24, y: 38))
        p.closeSubpath()
    }
    private static let rim = Path(roundedRect: CGRect(x: 22, y: 6, width: 56, height: 11), cornerRadius: 5.5)
    private static let stem = Path(roundedRect: CGRect(x: 43, y: 55, width: 14, height: 20), cornerRadius: 2)
    private static let base = Path(roundedRect: CGRect(x: 27, y: 73, width: 46, height: 15), cornerRadius: 5)
    private static let handles = Path { p in
        p.move(to: CGPoint(x: 27, y: 20))
        p.addCurve(to: CGPoint(x: 34, y: 47), control1: CGPoint(x: 4, y: 14), control2: CGPoint(x: 9, y: 45))
        p.move(to: CGPoint(x: 73, y: 20))
        p.addCurve(to: CGPoint(x: 66, y: 47), control1: CGPoint(x: 96, y: 14), control2: CGPoint(x: 91, y: 45))
    }
    .strokedPath(StrokeStyle(lineWidth: 7.5, lineCap: .round))
    private static let starShape = Path { p in
        for i in 0..<10 {
            let radius = i.isMultiple(of: 2) ? 11.0 : 5.4, angle = Double(i) * .pi / 5 - .pi / 2
            let point = CGPoint(x: 50 + radius * cos(angle), y: 35 + radius * sin(angle))
            if i == 0 { p.move(to: point) } else { p.addLine(to: point) }
        }
        p.closeSubpath()
    }
}

private extension GraphicsContext {
    /// Filled with softly rounded corners – nothing in this app has sharp tips.
    func solid(_ path: Path, _ color: Color) {
        fill(path, with: .color(color))
        stroke(path, with: .color(color), style: StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round))
    }

    /// The body behind a face: the same shape pulled down, darkest at the bottom.
    func body(_ path: Path, depth: Color, side: Color, drop: Int) {
        for step in stride(from: drop, to: 0, by: -1) { solid(path.offsetBy(dx: 0, dy: Double(step)), step > drop / 2 ? depth : side) }
    }
}
