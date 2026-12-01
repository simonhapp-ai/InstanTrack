import SceneKit
import SwiftUI
import InstanTrackKit

enum BodyMapPreset: String, CaseIterable, Identifiable {
    case frontUpper, backUpper, legs

    var id: String { rawValue }

    var title: String {
        switch self {
        case .frontUpper: "Vorne oben"
        case .backUpper: "Hinten oben"
        case .legs: "Beine"
        }
    }
}

/// Interactive 3D athlete, modelled procedurally from smooth lofted surfaces (elliptical
/// cross-sections interpolated with Catmull-Rom). Muscles are separate shell meshes that sit
/// on the body. **Contract:** every tappable muscle node is named after a `MuscleGroup` raw value,
/// so tap selection and the weekly heat map keep working when a real USDZ model drops in.
struct BodyMapView: UIViewRepresentable {
    var preset: BodyMapPreset
    var selected: MuscleGroup?
    /// 0…1 per muscle (e.g. sets this week) – grey → orange → red.
    var heat: [MuscleGroup: Double]
    var reduceMotion = false
    /// Increment to spin the body once around (360°).
    var spinTrigger = 0
    var onSelect: (MuscleGroup?) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(onSelect: onSelect) }

    func makeUIView(context: Context) -> SCNView {
        let view = SCNView()
        view.scene = context.coordinator.scene
        view.pointOfView = context.coordinator.camera
        view.backgroundColor = .clear
        view.antialiasingMode = .multisampling4X
        view.allowsCameraControl = false
        view.isAccessibilityElement = true
        view.accessibilityLabel = "3D-Körperkarte. Tippe auf einen Muskel, wische zum Drehen."
        view.addGestureRecognizer(UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.tapped(_:))))
        view.addGestureRecognizer(UIPanGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.panned(_:))))
        context.coordinator.apply(preset: preset, selected: selected, heat: heat, animated: false, reduceMotion: reduceMotion)
        return view
    }

    func updateUIView(_ view: SCNView, context: Context) {
        context.coordinator.onSelect = onSelect
        context.coordinator.apply(preset: preset, selected: selected, heat: heat, animated: !reduceMotion, reduceMotion: reduceMotion)
        context.coordinator.spin(trigger: spinTrigger, reduceMotion: reduceMotion)
    }

    @MainActor
    final class Coordinator: NSObject {
        let scene = SCNScene()
        let camera = SCNNode()
        let body = SCNNode()
        var onSelect: (MuscleGroup?) -> Void
        private var muscles: [MuscleGroup: [SCNNode]] = [:]
        private var currentPreset: BodyMapPreset?
        private var currentFocus: MuscleGroup?
        private var lastSpin = 0
        // The asset colour – `UIColor(Color.accentColor)` resolves to system blue outside a view.
        private let accent = UIColor(named: "AccentColor") ?? UIColor(red: 1, green: 0.42, blue: 0.18, alpha: 1)
        private let skin = UIColor(red: 0.86, green: 0.87, blue: 0.90, alpha: 1)
        private let muscleBase = UIColor(red: 0.66, green: 0.68, blue: 0.74, alpha: 1)
        private let hot = UIColor(red: 0.90, green: 0.22, blue: 0.10, alpha: 1)

        init(onSelect: @escaping (MuscleGroup?) -> Void) {
            self.onSelect = onSelect
            super.init()
            buildLights()
            buildAthlete()
        }

        // MARK: Studio

        private func buildLights() {
            let cameraObject = SCNCamera()
            cameraObject.fieldOfView = 32
            cameraObject.wantsHDR = false
            camera.camera = cameraObject
            scene.rootNode.addChildNode(camera)
            scene.rootNode.addChildNode(body)

            let ambient = SCNNode()
            ambient.light = SCNLight()
            ambient.light?.type = .ambient
            ambient.light?.intensity = 260
            scene.rootNode.addChildNode(ambient)
            // Key (warm, front-right-top), fill (cool, left), rim (behind-top) for a crisp silhouette.
            let lights: [(SCNVector3, CGFloat, UIColor)] = [
                (SCNVector3(1.6, 2.8, 3.0), 820, UIColor(red: 1, green: 0.97, blue: 0.92, alpha: 1)),
                (SCNVector3(-2.2, 1.4, 1.8), 300, UIColor(red: 0.88, green: 0.92, blue: 1, alpha: 1)),
                (SCNVector3(0.4, 2.6, -3.0), 700, .white),
            ]
            for (position, intensity, color) in lights {
                let light = SCNNode()
                light.light = SCNLight()
                light.light?.type = .directional
                light.light?.intensity = intensity
                light.light?.color = color
                light.position = position
                light.look(at: SCNVector3(0, 1.0, 0))
                scene.rootNode.addChildNode(light)
            }
        }

        // MARK: Athlete

        private func buildAthlete() {
            // Torso: V-taper from hips to shoulders.
            let torso: [LoftRing] = [
                .init(y: 1.54, rx: 0.058, rz: 0.055),
                .init(y: 1.505, rx: 0.100, rz: 0.070),
                .init(y: 1.47, rx: 0.155, rz: 0.088),
                .init(y: 1.43, rx: 0.186, rz: 0.104),
                .init(y: 1.36, rx: 0.186, rz: 0.114),
                .init(y: 1.28, rx: 0.172, rz: 0.114),
                .init(y: 1.18, rx: 0.150, rz: 0.104),
                .init(y: 1.07, rx: 0.134, rz: 0.094),
                .init(y: 0.98, rx: 0.144, rz: 0.096),
                .init(y: 0.90, rx: 0.160, rz: 0.102),
                .init(y: 0.83, rx: 0.150, rz: 0.096),
                .init(y: 0.78, rx: 0.090, rz: 0.070),
            ]
            let torsoNode = part(BodyMesh.loft(torso), parent: body)
            muscle(.chest, BodyMesh.patch(torso, theta: 0.04...1.3, heights: 1.22...1.44, bulge: 0.024, roundness: 2.6), on: torsoNode)
            muscle(.chest, BodyMesh.patch(torso, theta: -1.3 ... -0.04, heights: 1.22...1.44, bulge: 0.024, roundness: 2.6), on: torsoNode)
            muscle(.core, BodyMesh.patch(torso, theta: -0.5...0.5, heights: 0.94...1.21, bulge: 0.013, roundness: 3.2), on: torsoNode)
            muscle(.core, BodyMesh.patch(torso, theta: 0.55...1.35, heights: 0.96...1.18, bulge: 0.008), on: torsoNode)
            muscle(.core, BodyMesh.patch(torso, theta: -1.35 ... -0.55, heights: 0.96...1.18, bulge: 0.008), on: torsoNode)
            muscle(.back, BodyMesh.patch(torso, theta: (.pi - 1.45)...(.pi - 0.08), heights: 1.05...1.40, bulge: 0.02), on: torsoNode)
            muscle(.back, BodyMesh.patch(torso, theta: (.pi + 0.08)...(.pi + 1.45), heights: 1.05...1.40, bulge: 0.02), on: torsoNode)
            muscle(.back, BodyMesh.patch(torso, theta: (.pi - 0.75)...(.pi + 0.75), heights: 1.35...1.53, bulge: 0.016), on: torsoNode)

            // Neck and head.
            let neck: [LoftRing] = [.init(y: 1.60, rx: 0.045, rz: 0.048), .init(y: 1.53, rx: 0.048, rz: 0.05),
                                    .init(y: 1.47, rx: 0.062, rz: 0.058)]
            part(BodyMesh.loft(neck), parent: body)
            let head = part(SCNSphere(radius: 1), parent: body)
            (head.geometry as? SCNSphere)?.segmentCount = 48
            head.scale = SCNVector3(0.088, 0.108, 0.098)
            head.position = SCNVector3(0, 1.69, 0.008)

            // Arms (built hanging, then splayed slightly outward).
            let arm: [LoftRing] = [
                .init(y: 0.03, rx: 0.045, rz: 0.050),
                .init(y: 0.00, rx: 0.056, rz: 0.058),
                .init(y: -0.06, rx: 0.052, rz: 0.055),
                .init(y: -0.12, rx: 0.046, rz: 0.050),
                .init(y: -0.18, rx: 0.044, rz: 0.047),
                .init(y: -0.26, rx: 0.036, rz: 0.038),
                .init(y: -0.32, rx: 0.039, rz: 0.040),
                .init(y: -0.42, rx: 0.032, rz: 0.032),
                .init(y: -0.53, rx: 0.024, rz: 0.021),
            ]
            for side: Float in [1, -1] {
                let armNode = part(BodyMesh.loft(arm), parent: body)
                armNode.position = SCNVector3(side * 0.205, 1.43, 0)
                armNode.eulerAngles.z = side * 0.14
                let outer: ClosedRange<Float> = side > 0 ? -0.5...(.pi + 0.5) : -(.pi + 0.5)...0.5
                muscle(.shoulders, BodyMesh.patch(arm, theta: outer, heights: -0.14...0.04, bulge: 0.016, roundness: 2.4), on: armNode)
                muscle(.biceps, BodyMesh.patch(arm, theta: -1.0...1.0, heights: -0.25 ... -0.08, bulge: 0.016), on: armNode)
                muscle(.triceps, BodyMesh.patch(arm, theta: (.pi - 1.1)...(.pi + 1.1), heights: -0.26 ... -0.06, bulge: 0.014), on: armNode)
                let hand = part(SCNCapsule(capRadius: 0.026, height: 0.1), parent: armNode)
                hand.position = SCNVector3(0, -0.6, 0)
            }

            // Legs.
            let leg: [LoftRing] = [
                .init(y: 0.93, rx: 0.074, rz: 0.086),
                .init(y: 0.87, rx: 0.084, rz: 0.094),
                .init(y: 0.78, rx: 0.082, rz: 0.088),
                .init(y: 0.66, rx: 0.070, rz: 0.074),
                .init(y: 0.55, rx: 0.057, rz: 0.060),
                .init(y: 0.48, rx: 0.048, rz: 0.052),
                .init(y: 0.42, rx: 0.050, rz: 0.056, cz: -0.006),
                .init(y: 0.33, rx: 0.052, rz: 0.060, cz: -0.012),
                .init(y: 0.22, rx: 0.039, rz: 0.043, cz: -0.005),
                .init(y: 0.12, rx: 0.030, rz: 0.033),
                .init(y: 0.06, rx: 0.028, rz: 0.030),
            ]
            for side: Float in [1, -1] {
                let legNode = part(BodyMesh.loft(leg), parent: body)
                legNode.position = SCNVector3(side * 0.092, 0, 0)
                muscle(.quads, BodyMesh.patch(leg, theta: -1.35...1.35, heights: 0.50...0.88, bulge: 0.02, roundness: 2.2), on: legNode)
                muscle(.hamstrings, BodyMesh.patch(leg, theta: (.pi - 1.15)...(.pi + 1.15), heights: 0.52...0.80, bulge: 0.016), on: legNode)
                muscle(.glutes, BodyMesh.patch(leg, theta: (.pi - 1.4)...(.pi + 1.4), heights: 0.77...0.93, bulge: 0.03, roundness: 2.4), on: legNode)
                muscle(.calves, BodyMesh.patch(leg, theta: (.pi - 1.25)...(.pi + 1.25), heights: 0.20...0.45, bulge: 0.018), on: legNode)
                let foot = part(SCNBox(width: 0.075, height: 0.05, length: 0.2, chamferRadius: 0.025), parent: legNode)
                foot.position = SCNVector3(0, 0.035, 0.045)
            }
        }

        @discardableResult
        private func part(_ geometry: SCNGeometry, parent: SCNNode) -> SCNNode {
            geometry.materials = [material(color: skin, rim: 0.22, specular: 0.08)]
            let node = SCNNode(geometry: geometry)
            node.name = "body"
            parent.addChildNode(node)
            return node
        }

        private func muscle(_ group: MuscleGroup, _ geometry: SCNGeometry, on parent: SCNNode) {
            let material = material(color: muscleBase, rim: 0.3, specular: 0.22)
            material.isDoubleSided = true
            geometry.materials = [material]
            let node = SCNNode(geometry: geometry)
            node.name = group.rawValue
            parent.addChildNode(node)
            muscles[group, default: []].append(node)
        }

        /// Soft matte with a subtle glassy rim (fresnel) – reads well on light and dark cards.
        private func material(color: UIColor, rim: Double, specular: CGFloat) -> SCNMaterial {
            let material = SCNMaterial()
            material.lightingModel = .blinn
            material.diffuse.contents = color
            material.specular.contents = UIColor(white: specular, alpha: 1)
            material.shininess = 0.35
            material.shaderModifiers = [.fragment: """
                #pragma arguments
                float rimStrength;
                #pragma body
                float3 n = normalize(_surface.normal);
                float3 v = normalize(_surface.view);
                float rim = pow(1.0 - saturate(dot(n, v)), 3.0);
                _output.color.rgb += rim * rimStrength;
                """]
            material.setValue(NSNumber(value: rim), forKey: "rimStrength")
            return material
        }

        // MARK: State

        func apply(preset: BodyMapPreset, selected: MuscleGroup?, heat: [MuscleGroup: Double], animated: Bool, reduceMotion: Bool) {
            SCNTransaction.begin()
            SCNTransaction.animationDuration = animated ? 0.55 : 0
            SCNTransaction.animationTimingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            if selected != currentFocus || preset != currentPreset {
                if let selected {
                    focus(on: selected)
                } else {
                    show(preset)
                }
                currentFocus = selected
                currentPreset = preset
            }
            for (group, nodes) in muscles {
                let intensity = CGFloat(min(1, max(0, heat[group] ?? 0)))
                let color: UIColor = group == selected ? accent : heatColor(intensity)
                for node in nodes {
                    node.geometry?.firstMaterial?.diffuse.contents = color
                    node.geometry?.firstMaterial?.emission.contents = group == selected ? accent.withAlphaComponent(0.4) : UIColor.black
                }
            }
            SCNTransaction.commit()
        }

        private func show(_ preset: BodyMapPreset) {
            body.removeAllActions()
            switch preset {
            case .frontUpper:
                camera.position = SCNVector3(0, 1.24, 2.05)
                camera.look(at: SCNVector3(0, 1.18, 0))
                body.eulerAngles.y = 0
            case .backUpper:
                camera.position = SCNVector3(0, 1.24, 2.05)
                camera.look(at: SCNVector3(0, 1.18, 0))
                body.eulerAngles.y = .pi
            case .legs:
                camera.position = SCNVector3(0, 0.58, 2.1)
                camera.look(at: SCNVector3(0, 0.52, 0))
                body.eulerAngles.y = 0
            }
        }

        /// Turns the muscle towards the camera and zooms in gently.
        private func focus(on group: MuscleGroup) {
            body.removeAllActions()
            let backSide: Set<MuscleGroup> = [.back, .triceps, .hamstrings, .glutes, .calves]
            body.eulerAngles.y = backSide.contains(group) ? .pi : 0
            guard let nodes = muscles[group], !nodes.isEmpty else { return }
            // Centre of the muscle in world space after the rotation.
            let centers = nodes.map { node -> SCNVector3 in
                let (center, _) = node.boundingSphere
                let local = node.convertPosition(center, to: body)
                let angle = body.eulerAngles.y
                return SCNVector3(local.x * cos(angle) + local.z * sin(angle), local.y, -local.x * sin(angle) + local.z * cos(angle))
            }
            let count = Float(centers.count)
            let center = SCNVector3(centers.map(\.x).reduce(0, +) / count * 0.5,
                                    centers.map(\.y).reduce(0, +) / count,
                                    centers.map(\.z).reduce(0, +) / count)
            camera.position = SCNVector3(center.x, center.y + 0.04, center.z + 1.25)
            camera.look(at: center)
        }

        func spin(trigger: Int, reduceMotion: Bool) {
            guard trigger != lastSpin else { return }
            lastSpin = trigger
            guard !reduceMotion else { return }
            let action = SCNAction.rotateBy(x: 0, y: .pi * 2, z: 0, duration: 2.4)
            action.timingMode = .easeInEaseOut
            body.runAction(action)
        }

        /// Untrained muscles stay grey; trained ones go from soft orange to a saturated red-orange.
        private func heatColor(_ intensity: CGFloat) -> UIColor {
            guard intensity > 0 else { return muscleBase }
            let t = min(1, intensity)
            if t < 0.6 { return blend(muscleBase, accent, 0.35 + t / 0.6 * 0.65) }
            return blend(accent, hot, (t - 0.6) / 0.4 * 0.7)
        }

        private func blend(_ a: UIColor, _ b: UIColor, _ t: CGFloat) -> UIColor {
            var (r1, g1, b1, a1): (CGFloat, CGFloat, CGFloat, CGFloat) = (0, 0, 0, 0)
            var (r2, g2, b2, a2): (CGFloat, CGFloat, CGFloat, CGFloat) = (0, 0, 0, 0)
            a.getRed(&r1, green: &g1, blue: &b1, alpha: &a1)
            b.getRed(&r2, green: &g2, blue: &b2, alpha: &a2)
            return UIColor(red: r1 + (r2 - r1) * t, green: g1 + (g2 - g1) * t, blue: b1 + (b2 - b1) * t, alpha: 1)
        }

        // MARK: Gestures

        @objc func tapped(_ recognizer: UITapGestureRecognizer) {
            guard let view = recognizer.view as? SCNView else { return }
            let hits = view.hitTest(recognizer.location(in: view), options: [.searchMode: SCNHitTestSearchMode.closest.rawValue])
            let group = hits.first?.node.name.flatMap(MuscleGroup.init(rawValue:))
            onSelect(group)
        }

        /// Free 360° rotation with a little momentum.
        @objc func panned(_ recognizer: UIPanGestureRecognizer) {
            guard let view = recognizer.view else { return }
            switch recognizer.state {
            case .began:
                body.removeAllActions()
            case .changed:
                body.eulerAngles.y += Float(recognizer.translation(in: view).x) * 0.012
                recognizer.setTranslation(.zero, in: view)
            case .ended:
                let velocity = recognizer.velocity(in: view).x
                let momentum = SCNAction.rotateBy(x: 0, y: CGFloat(velocity) * 0.0012, z: 0, duration: 0.7)
                momentum.timingMode = .easeOut
                body.runAction(momentum)
            default:
                break
            }
        }
    }
}

// MARK: - Procedural mesh

/// One elliptical cross-section of a body part (y = height, centre offset cx/cz).
nonisolated struct LoftRing: Sendable {
    var y: Float
    var rx: Float
    var rz: Float
    var cx: Float = 0
    var cz: Float = 0
}

/// Smooth surfaces from a few cross-sections. θ = 0 faces the camera (+z), θ = π/2 is +x.
nonisolated enum BodyMesh {
    /// Catmull-Rom between rings → smooth silhouettes with few control values.
    static func smooth(_ rings: [LoftRing], samples: Int = 6) -> [LoftRing] {
        guard rings.count > 2 else { return rings }
        func cr(_ p0: Float, _ p1: Float, _ p2: Float, _ p3: Float, _ t: Float) -> Float {
            let t2 = t * t, t3 = t2 * t
            return 0.5 * ((2 * p1) + (-p0 + p2) * t + (2 * p0 - 5 * p1 + 4 * p2 - p3) * t2 + (-p0 + 3 * p1 - 3 * p2 + p3) * t3)
        }
        var result: [LoftRing] = []
        for i in 0..<(rings.count - 1) {
            let p0 = rings[max(0, i - 1)], p1 = rings[i], p2 = rings[i + 1], p3 = rings[min(rings.count - 1, i + 2)]
            for s in 0..<samples {
                let t = Float(s) / Float(samples)
                result.append(LoftRing(y: cr(p0.y, p1.y, p2.y, p3.y, t), rx: cr(p0.rx, p1.rx, p2.rx, p3.rx, t),
                                       rz: cr(p0.rz, p1.rz, p2.rz, p3.rz, t), cx: cr(p0.cx, p1.cx, p2.cx, p3.cx, t),
                                       cz: cr(p0.cz, p1.cz, p2.cz, p3.cz, t)))
            }
        }
        result.append(rings[rings.count - 1])
        return result
    }

    /// Closed tube through the rings (top to bottom), with end caps.
    static func loft(_ rings: [LoftRing], segments: Int = 56) -> SCNGeometry {
        let dense = smooth(rings)
        var grid: [[SIMD3<Float>]] = dense.map { ring in
            (0...segments).map { s in
                let theta = Float(s) / Float(segments) * 2 * .pi
                return SIMD3(ring.cx + ring.rx * sin(theta), ring.y, ring.cz + ring.rz * cos(theta))
            }
        }
        // Caps: collapse to the ring centre.
        if let first = dense.first, let last = dense.last {
            grid.insert(Array(repeating: SIMD3(first.cx, first.y + 0.004, first.cz), count: segments + 1), at: 0)
            grid.append(Array(repeating: SIMD3(last.cx, last.y - 0.004, last.cz), count: segments + 1))
        }
        let centers = [SIMD3(dense[0].cx, dense[0].y, dense[0].cz)] + dense.map { SIMD3($0.cx, $0.y, $0.cz) }
            + [SIMD3(dense[dense.count - 1].cx, dense[dense.count - 1].y, dense[dense.count - 1].cz)]
        return geometry(grid: grid, centers: centers, wrap: true)
    }

    /// The cross-section at any height (linear between the smoothed rings).
    static func ring(at y: Float, in dense: [LoftRing]) -> LoftRing {
        guard let first = dense.first, let last = dense.last else { return LoftRing(y: y, rx: 0, rz: 0) }
        if y >= first.y { return first }
        if y <= last.y { return last }
        for i in 0..<(dense.count - 1) where dense[i].y >= y && dense[i + 1].y <= y {
            let a = dense[i], b = dense[i + 1]
            let t = (a.y - y) / max(0.0001, a.y - b.y)
            return LoftRing(y: y, rx: a.rx + (b.rx - a.rx) * t, rz: a.rz + (b.rz - a.rz) * t,
                            cx: a.cx + (b.cx - a.cx) * t, cz: a.cz + (b.cz - a.cz) * t)
        }
        return last
    }

    /// A muscle belly on the loft: an oval (superellipse, `roundness` 2 = ellipse, higher = squarer)
    /// inside the angle/height window, domed outward and floating a hair above the body so taps hit it.
    static func patch(_ rings: [LoftRing], theta: ClosedRange<Float>, heights: ClosedRange<Float>,
                      bulge: Float, roundness: Float = 2, lift: Float = 0.0035,
                      radial: Int = 12, around: Int = 40) -> SCNGeometry {
        let dense = smooth(rings, samples: 10)
        let midTheta = (theta.lowerBound + theta.upperBound) / 2, halfTheta = (theta.upperBound - theta.lowerBound) / 2
        let midY = (heights.lowerBound + heights.upperBound) / 2, halfY = (heights.upperBound - heights.lowerBound) / 2
        var grid: [[SIMD3<Float>]] = []
        var centers: [SIMD3<Float>] = []
        for r in 0...radial {
            let radius = Float(r) / Float(radial)
            var row: [SIMD3<Float>] = []
            for a in 0...around {
                // Clockwise in (θ, y) so faces wind like the loft.
                let phi = -Float(a) / Float(around) * 2 * .pi
                let cosPhi = cos(phi), sinPhi = sin(phi)
                // Superellipse outline.
                let s = radius * copysign(pow(abs(cosPhi), 2 / roundness), cosPhi)
                let t = radius * copysign(pow(abs(sinPhi), 2 / roundness), sinPhi)
                let angle = midTheta + halfTheta * s
                let y = midY + halfY * t
                let ring = ring(at: y, in: dense)
                let swell = lift + bulge * pow(max(0, 1 - radius * radius), 0.7)
                row.append(SIMD3(ring.cx + (ring.rx + swell) * sin(angle), y, ring.cz + (ring.rz + swell) * cos(angle)))
            }
            grid.append(row)
            let center = ring(at: midY, in: dense)
            centers.append(SIMD3(center.cx, midY, center.cz))
        }
        return geometry(grid: grid, centers: centers, wrap: true, radialCenter: true)
    }

    /// Triangulates a row-major grid (rows top → bottom, columns with increasing θ) with
    /// counter-clockwise faces seen from outside and smooth, outward-facing normals.
    static func geometry(grid: [[SIMD3<Float>]], centers: [SIMD3<Float>], wrap: Bool, radialCenter: Bool = false) -> SCNGeometry {
        let rows = grid.count, columns = grid.first?.count ?? 0
        guard rows >= 2, columns >= 2 else { return SCNGeometry() }
        var positions: [SIMD3<Float>] = []
        positions.reserveCapacity(rows * columns)
        for row in grid { positions.append(contentsOf: row) }
        var normals = [SIMD3<Float>](repeating: .zero, count: positions.count)
        var indices: [UInt32] = []
        func index(_ r: Int, _ c: Int) -> Int { r * columns + c }
        for r in 0..<(rows - 1) {
            for c in 0..<(columns - 1) {
                let a = index(r, c), b = index(r, c + 1), cc = index(r + 1, c), d = index(r + 1, c + 1)
                for (i, j, k) in [(a, cc, b), (b, cc, d)] {
                    let n = cross(positions[j] - positions[i], positions[k] - positions[i])
                    normals[i] += n; normals[j] += n; normals[k] += n
                    indices.append(contentsOf: [UInt32(i), UInt32(j), UInt32(k)])
                }
            }
        }
        if wrap {
            // Seam: the first and last column share position – share the normal too.
            for r in 0..<rows {
                let sum = normals[index(r, 0)] + normals[index(r, columns - 1)]
                normals[index(r, 0)] = sum
                normals[index(r, columns - 1)] = sum
            }
        }
        for r in 0..<rows {
            let center = centers[min(r, centers.count - 1)]
            for c in 0..<columns {
                let i = index(r, c)
                var n = normals[i]
                // Outward = away from the body axis at this vertex's height.
                let axis = radialCenter ? SIMD3(center.x, positions[i].y, center.z) : center
                let radial = positions[i] - axis
                if simd_length(n) < 1e-9 { n = radial }
                if simd_dot(n, radial) < 0 { n = -n }
                normals[i] = simd_normalize(n)
            }
        }
        let vertexSource = SCNGeometrySource(vertices: positions.map { SCNVector3($0.x, $0.y, $0.z) })
        let normalSource = SCNGeometrySource(normals: normals.map { SCNVector3($0.x, $0.y, $0.z) })
        let element = SCNGeometryElement(indices: indices, primitiveType: .triangles)
        return SCNGeometry(sources: [vertexSource, normalSource], elements: [element])
    }
}
