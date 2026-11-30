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

/// Interactive 3D body built from primitives (placeholder for a real anatomy model).
/// Muscle nodes are named after `MuscleGroup` raw values – a real USDZ model only needs
/// the same node names to drop in.
struct BodyMapView: UIViewRepresentable {
    var preset: BodyMapPreset
    var selected: MuscleGroup?
    /// 0…1 per muscle (e.g. sets this week) – tints the muscles.
    var heat: [MuscleGroup: Double]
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
        context.coordinator.apply(preset: preset, selected: selected, heat: heat, animated: false)
        return view
    }

    func updateUIView(_ view: SCNView, context: Context) {
        context.coordinator.onSelect = onSelect
        context.coordinator.apply(preset: preset, selected: selected, heat: heat, animated: true)
    }

    @MainActor
    final class Coordinator: NSObject {
        let scene = SCNScene()
        let camera = SCNNode()
        let body = SCNNode()
        var onSelect: (MuscleGroup?) -> Void
        private var muscles: [MuscleGroup: [SCNNode]] = [:]
        private var currentPreset: BodyMapPreset?
        private let accent = UIColor(Color.accentColor)
        private let skin = UIColor(red: 0.80, green: 0.80, blue: 0.83, alpha: 1)
        private let muscleBase = UIColor(red: 0.58, green: 0.60, blue: 0.66, alpha: 1)

        init(onSelect: @escaping (MuscleGroup?) -> Void) {
            self.onSelect = onSelect
            super.init()
            build()
        }

        // MARK: Scene

        private func build() {
            let cameraObject = SCNCamera()
            cameraObject.fieldOfView = 34
            camera.camera = cameraObject
            scene.rootNode.addChildNode(camera)
            scene.rootNode.addChildNode(body)

            // Blinn instead of PBR: predictable brightness on a white or dark card.
            let ambient = SCNNode()
            ambient.light = SCNLight()
            ambient.light?.type = .ambient
            ambient.light?.intensity = 320
            scene.rootNode.addChildNode(ambient)
            for (position, intensity) in [(SCNVector3(1.4, 2.6, 3.0), 760.0), (SCNVector3(-1.6, 1.8, -2.4), 300.0)] {
                let light = SCNNode()
                light.light = SCNLight()
                light.light?.type = .directional
                light.light?.intensity = intensity
                light.position = position
                light.look(at: SCNVector3(0, 1.0, 0))
                scene.rootNode.addChildNode(light)
            }

            // Neutral body parts.
            add(SCNSphere(radius: 0.105), at: SCNVector3(0, 1.62, 0))
            add(SCNCylinder(radius: 0.05, height: 0.1), at: SCNVector3(0, 1.5, 0))
            add(SCNCapsule(capRadius: 0.16, height: 0.58), at: SCNVector3(0, 1.2, 0), scale: SCNVector3(1.12, 1, 0.72))
            add(SCNBox(width: 0.3, height: 0.15, length: 0.2, chamferRadius: 0.06), at: SCNVector3(0, 0.88, 0))
            for side: Float in [-1, 1] {
                add(SCNCapsule(capRadius: 0.038, height: 0.25), at: SCNVector3(side * 0.29, 0.95, 0.01), euler: SCNVector3(0, 0, side * 0.08))
                add(SCNSphere(radius: 0.04), at: SCNVector3(side * 0.3, 0.8, 0.01))
                add(SCNSphere(radius: 0.05), at: SCNVector3(side * 0.095, 0.4, 0.01))
                add(SCNCapsule(capRadius: 0.042, height: 0.32), at: SCNVector3(side * 0.095, 0.23, 0.02))
                add(SCNBox(width: 0.08, height: 0.05, length: 0.2, chamferRadius: 0.02), at: SCNVector3(side * 0.095, 0.04, 0.04))
            }

            // Muscles.
            add(SCNBox(width: 0.17, height: 0.25, length: 0.05, chamferRadius: 0.03), at: SCNVector3(0, 1.06, 0.095), group: .core)
            add(SCNBox(width: 0.2, height: 0.12, length: 0.05, chamferRadius: 0.03), at: SCNVector3(0, 1.43, -0.065), group: .back)
            for side: Float in [-1, 1] {
                add(SCNSphere(radius: 0.095), at: SCNVector3(side * 0.085, 1.31, 0.075), scale: SCNVector3(1.15, 0.8, 0.5), group: .chest)
                add(SCNSphere(radius: 0.076), at: SCNVector3(side * 0.215, 1.39, 0), group: .shoulders)
                add(SCNSphere(radius: 0.1), at: SCNVector3(side * 0.095, 1.22, -0.075), scale: SCNVector3(1.0, 1.5, 0.45), group: .back)
                add(SCNCapsule(capRadius: 0.045, height: 0.25), at: SCNVector3(side * 0.255, 1.2, 0.022), euler: SCNVector3(0, 0, side * 0.1), group: .biceps)
                add(SCNCapsule(capRadius: 0.047, height: 0.26), at: SCNVector3(side * 0.257, 1.21, -0.026), euler: SCNVector3(0, 0, side * 0.1), group: .triceps)
                add(SCNSphere(radius: 0.085), at: SCNVector3(side * 0.075, 0.86, -0.07), scale: SCNVector3(1, 1, 0.75), group: .glutes)
                add(SCNCapsule(capRadius: 0.072, height: 0.4), at: SCNVector3(side * 0.095, 0.6, 0.026), group: .quads)
                add(SCNCapsule(capRadius: 0.066, height: 0.36), at: SCNVector3(side * 0.095, 0.61, -0.03), group: .hamstrings)
                add(SCNCapsule(capRadius: 0.052, height: 0.3), at: SCNVector3(side * 0.095, 0.24, -0.022), group: .calves)
            }
        }

        private func add(_ geometry: SCNGeometry, at position: SCNVector3, scale: SCNVector3 = SCNVector3(1, 1, 1),
                         euler: SCNVector3 = SCNVector3(0, 0, 0), group: MuscleGroup? = nil) {
            let material = SCNMaterial()
            material.lightingModel = .blinn
            material.specular.contents = UIColor(white: 0.18, alpha: 1)
            material.shininess = 0.25
            material.diffuse.contents = group == nil ? skin : muscleBase
            geometry.materials = [material]
            let node = SCNNode(geometry: geometry)
            node.position = position
            node.scale = scale
            node.eulerAngles = euler
            if let group {
                node.name = group.rawValue
                muscles[group, default: []].append(node)
            } else {
                node.name = "body"
            }
            body.addChildNode(node)
        }

        // MARK: State

        func apply(preset: BodyMapPreset, selected: MuscleGroup?, heat: [MuscleGroup: Double], animated: Bool) {
            SCNTransaction.begin()
            SCNTransaction.animationDuration = animated ? 0.45 : 0
            SCNTransaction.animationTimingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            if preset != currentPreset {
                switch preset {
                case .frontUpper:
                    camera.position = SCNVector3(0, 1.26, 2.0)
                    camera.look(at: SCNVector3(0, 1.2, 0))
                    body.eulerAngles.y = 0
                case .backUpper:
                    camera.position = SCNVector3(0, 1.26, 2.0)
                    camera.look(at: SCNVector3(0, 1.2, 0))
                    body.eulerAngles.y = .pi
                case .legs:
                    camera.position = SCNVector3(0, 0.6, 2.05)
                    camera.look(at: SCNVector3(0, 0.5, 0))
                    body.eulerAngles.y = 0
                }
                currentPreset = preset
            }
            for (group, nodes) in muscles {
                let intensity = min(1, max(0, heat[group] ?? 0))
                let color: UIColor = group == selected ? accent : heatColor(CGFloat(intensity))
                for node in nodes {
                    node.geometry?.firstMaterial?.diffuse.contents = color
                    node.geometry?.firstMaterial?.emission.contents = group == selected ? accent.withAlphaComponent(0.35) : UIColor.black
                }
            }
            SCNTransaction.commit()
        }

        /// Untrained muscles stay grey; trained ones go from light to full orange (no muddy grey/orange mix).
        private func heatColor(_ intensity: CGFloat) -> UIColor {
            guard intensity > 0 else { return muscleBase }
            var (hue, saturation, brightness, alpha): (CGFloat, CGFloat, CGFloat, CGFloat) = (0, 0, 0, 0)
            accent.getHue(&hue, saturation: &saturation, brightness: &brightness, alpha: &alpha)
            return UIColor(hue: hue, saturation: saturation * (0.3 + 0.55 * intensity), brightness: 0.97, alpha: 1)
        }

        // MARK: Gestures

        @objc func tapped(_ recognizer: UITapGestureRecognizer) {
            guard let view = recognizer.view as? SCNView else { return }
            let hits = view.hitTest(recognizer.location(in: view), options: [.searchMode: SCNHitTestSearchMode.closest.rawValue])
            let group = hits.first?.node.name.flatMap(MuscleGroup.init(rawValue:))
            onSelect(group)
        }

        @objc func panned(_ recognizer: UIPanGestureRecognizer) {
            guard let view = recognizer.view else { return }
            let translation = recognizer.translation(in: view)
            body.eulerAngles.y += Float(translation.x) * 0.012
            recognizer.setTranslation(.zero, in: view)
        }
    }
}
