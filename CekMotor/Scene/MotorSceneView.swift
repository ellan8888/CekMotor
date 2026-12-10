import SwiftUI
import SceneKit
import MotorCore

/// Cara model ditampilkan.
struct MotorSceneState: Equatable {
    /// Tampilan tembus pandang (X-ray) untuk melihat komponen di dalam bodi.
    var xray: Bool = false
    /// Tag yang disorot beserta warnanya (hex). Saat X-ray, yang lain jadi transparan.
    var highlights: [String: String] = [:]
    /// Tag yang sedang dipilih: kamera berputar ke sisi yang paling pas, sorotannya berdenyut.
    var focusedTag: String? = nil
}

struct MotorSceneView: UIViewRepresentable {
    var resource: String
    var bodyHex: String
    var state: MotorSceneState
    var onTapTag: (String) -> Void = { _ in }

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> SCNView {
        let view = SCNView(frame: .zero)
        view.backgroundColor = .clear
        view.antialiasingMode = .multisampling4X
        view.preferredFramesPerSecond = 60
        view.rendersContinuously = false
        view.isPlaying = true
        view.autoenablesDefaultLighting = false
        context.coordinator.setup(view: view, resource: resource, bodyHex: bodyHex)
        context.coordinator.onTapTag = onTapTag
        context.coordinator.apply(state, animated: false)
        return view
    }

    func updateUIView(_ view: SCNView, context: Context) {
        let c = context.coordinator
        c.onTapTag = onTapTag
        if c.resource != resource {
            c.setup(view: view, resource: resource, bodyHex: bodyHex)
            c.apply(state, animated: false)
            return
        }
        if c.bodyHex != bodyHex { c.setBodyColor(bodyHex) }
        if c.lastState != state { c.apply(state, animated: true) }
    }

    @MainActor
    final class Coordinator: NSObject {
        var resource = ""
        var bodyHex = ""
        var lastState: MotorSceneState?
        var onTapTag: (String) -> Void = { _ in }

        private weak var view: SCNView?
        private var model: LoadedMotorModel?
        private let scene = SCNScene()
        private let turntable = SCNNode()   // diputar (yaw) oleh gestur
        private let cameraNode = SCNNode()
        private var yaw: Float = 0
        private var zoom: Float = 1
        private var panStartYaw: Float = 0
        private var pinchStartZoom: Float = 1
        private var ghostMaterial = SCNMaterial()
        private var highlightMaterials: [String: SCNMaterial] = [:]

        /// Sudut kamera bawaan: 3/4 depan sisi kiri (sisi CVT), seperti foto katalog.
        private let cameraOffset = SIMD3<Float>(1.95, 1.05, -2.75) * 1.32
        private let target = SIMD3<Float>(0, 0.5, 0)

        func setup(view: SCNView, resource: String, bodyHex: String) {
            self.view = view
            self.resource = resource
            self.bodyHex = bodyHex
            scene.rootNode.childNodes.forEach { $0.removeFromParentNode() }
            turntable.childNodes.forEach { $0.removeFromParentNode() }
            scene.background.contents = UIColor.clear
            scene.lightingEnvironment.contents = StudioEnvironment.image()
            scene.lightingEnvironment.intensity = 1.6

            scene.rootNode.addChildNode(turntable)
            do {
                let m = try MotorModelLoader.load(resource, bodyHex: bodyHex)
                model = m
                turntable.addChildNode(m.root)
            } catch {
                model = nil
                let text = SCNText(string: "Model 3D gagal dimuat", extrusionDepth: 0.01)
                text.font = .systemFont(ofSize: 0.1)
                turntable.addChildNode(SCNNode(geometry: text))
            }

            setupLights()
            setupFloor()
            setupCamera()
            ghostMaterial = makeGhost()

            view.scene = scene
            view.pointOfView = cameraNode
            view.gestureRecognizers?.forEach { view.removeGestureRecognizer($0) }
            view.addGestureRecognizer(UIPanGestureRecognizer(target: self, action: #selector(handlePan(_:))))
            view.addGestureRecognizer(UIPinchGestureRecognizer(target: self, action: #selector(handlePinch(_:))))
            let tap = UITapGestureRecognizer(target: self, action: #selector(handleTap(_:)))
            view.addGestureRecognizer(tap)
            let doubleTap = UITapGestureRecognizer(target: self, action: #selector(handleDoubleTap(_:)))
            doubleTap.numberOfTapsRequired = 2
            view.addGestureRecognizer(doubleTap)
            tap.require(toFail: doubleTap)
        }

        private func setupLights() {
            let key = SCNLight()
            key.type = .directional
            key.intensity = 900
            key.color = UIColor.white
            key.castsShadow = true
            key.shadowMode = .deferred
            key.shadowColor = UIColor.black.withAlphaComponent(0.55)
            key.shadowRadius = 8
            key.shadowSampleCount = 16
            key.shadowMapSize = CGSize(width: 2048, height: 2048)
            key.orthographicScale = 1.6
            key.automaticallyAdjustsShadowProjection = true
            let keyNode = SCNNode()
            keyNode.light = key
            keyNode.position = SCNVector3(1.2, 3.0, 1.0)
            keyNode.look(at: SCNVector3(0, 0.4, 0))
            scene.rootNode.addChildNode(keyNode)

            // Cahaya hangat dari belakang (pinggiran oranye seperti kartu aplikasi)
            let rim = SCNLight()
            rim.type = .directional
            rim.intensity = 650
            rim.color = UIColor(red: 1.0, green: 0.62, blue: 0.3, alpha: 1)
            let rimNode = SCNNode()
            rimNode.light = rim
            rimNode.position = SCNVector3(-2.0, 1.4, 1.6)
            rimNode.look(at: SCNVector3(0, 0.5, 0))
            scene.rootNode.addChildNode(rimNode)

            let fill = SCNLight()
            fill.type = .ambient
            fill.intensity = 120
            fill.color = UIColor(white: 0.9, alpha: 1)
            let fillNode = SCNNode()
            fillNode.light = fill
            scene.rootNode.addChildNode(fillNode)
        }

        private func setupFloor() {
            let plane = SCNPlane(width: 6, height: 6)
            let m = SCNMaterial()
            m.lightingModel = .shadowOnly
            m.diffuse.contents = UIColor.clear
            plane.materials = [m]
            let node = SCNNode(geometry: plane)
            node.eulerAngles.x = -.pi / 2
            node.castsShadow = false
            node.name = "floor"
            scene.rootNode.addChildNode(node)
        }

        private func setupCamera() {
            let cam = SCNCamera()
            cam.fieldOfView = 28
            cam.zNear = 0.05
            cam.zFar = 30
            cam.wantsHDR = true
            cam.wantsExposureAdaptation = false
            cam.exposureOffset = -0.15
            cam.bloomIntensity = 0.35
            cam.bloomThreshold = 0.85
            cam.bloomBlurRadius = 8
            cam.screenSpaceAmbientOcclusionIntensity = 0.6
            cameraNode.camera = cam
            scene.rootNode.addChildNode(cameraNode)
            updateCamera()
        }

        private func updateCamera() {
            let off = cameraOffset * zoom
            cameraNode.simdPosition = target + off
            cameraNode.simdLook(at: target, up: SIMD3<Float>(0, 1, 0), localFront: SIMD3<Float>(0, 0, -1))
        }

        private func makeGhost() -> SCNMaterial {
            let m = SCNMaterial()
            m.lightingModel = .physicallyBased
            m.diffuse.contents = UIColor(red: 0.78, green: 0.72, blue: 0.66, alpha: 1)
            m.metalness.contents = 0.0
            m.roughness.contents = 0.5
            m.emission.contents = UIColor(red: 0.35, green: 0.3, blue: 0.27, alpha: 1)
            m.blendMode = .alpha
            m.writesToDepthBuffer = false
            m.readsFromDepthBuffer = true
            m.isDoubleSided = false
            return m
        }

        private func highlightMaterial(_ hex: String) -> SCNMaterial {
            if let m = highlightMaterials[hex] { return m }
            let m = SCNMaterial()
            m.lightingModel = .physicallyBased
            let c = UIColor(hex: hex)
            m.diffuse.contents = c
            m.emission.contents = c
            m.emission.intensity = 0.7
            m.writesToDepthBuffer = true
            m.metalness.contents = 0.2
            m.roughness.contents = 0.4
            highlightMaterials[hex] = m
            return m
        }

        func setBodyColor(_ hex: String) {
            bodyHex = hex
            MotorModelLoader.applyBodyColor(hex, to: model?.materialsByName["body"])
        }

        func apply(_ state: MotorSceneState, animated: Bool) {
            let previous = lastState
            lastState = state
            guard let model else { return }

            // Tembus pandang memakai opacity node (lebih andal daripada transparency material di SceneKit):
            // bagian lain jadi "hantu" pucat, bagian yang disorot tetap padat dan bercahaya.
            SCNTransaction.begin()
            SCNTransaction.animationDuration = animated ? 0.35 : 0
            for node in model.partNodes {
                guard let name = node.name else { continue }
                let tag = model.tagByNodeName[name]
                // Komponen dalam hanya tampil saat X-ray (di tampilan biasa tertutup bodi).
                node.isHidden = model.internalNodeNames.contains(name) && !state.xray
                if let tag, let hex = state.highlights[tag] {
                    node.geometry?.firstMaterial = highlightMaterial(hex)
                    node.opacity = 1
                    node.renderingOrder = 20
                    node.castsShadow = true
                } else if state.xray {
                    node.geometry?.firstMaterial = ghostMaterial
                    node.opacity = 0.16
                    node.renderingOrder = 10
                    node.castsShadow = false
                } else if let original = model.originalMaterials[name] {
                    node.geometry?.firstMaterial = original
                    node.opacity = 1
                    node.renderingOrder = 0
                    node.castsShadow = true
                }
            }
            SCNTransaction.commit()

            // Denyut pada komponen yang dipilih
            for m in highlightMaterials.values { m.emission.intensity = 0.7 }
            model.partNodes.forEach { $0.removeAction(forKey: "pulse") }
            if let tag = state.focusedTag, let hex = state.highlights[tag] {
                let m = highlightMaterial(hex)
                let pulse = SCNAction.customAction(duration: 1.4) { _, t in
                    let phase: Double = Double(t) / 1.4
                    let wave: Double = 0.5 - 0.5 * cos(phase * 2.0 * Double.pi)
                    let value: Double = 0.55 + 0.6 * wave
                    m.emission.intensity = CGFloat(value)
                }
                model.nodes(withTags: [tag]).first?.runAction(.repeatForever(pulse), forKey: "pulse")
                if previous?.focusedTag != tag { rotate(toShow: tag, animated: animated) }
            }
        }

        // MARK: Kamera & gestur

        /// Tag di sisi kanan motor (knalpot/radiator) diperlihatkan dari kanan.
        private static let rightSideTags: Set<String> = [PartTag.coolant, PartTag.brakeRear]

        private func rotate(toShow tag: String, animated: Bool) {
            let rightYaw = 2 * atan2(cameraOffset.z.magnitude, cameraOffset.x)
            let goal: Float = Self.rightSideTags.contains(tag) ? rightYaw : 0
            setYaw(goal, animated: animated)
        }

        private func setYaw(_ value: Float, animated: Bool) {
            yaw = value
            let action = SCNAction.rotateTo(x: 0, y: CGFloat(value), z: 0, duration: animated ? 0.7 : 0, usesShortestUnitArc: true)
            action.timingMode = .easeInEaseOut
            turntable.runAction(action, forKey: "yaw")
        }

        @objc private func handlePan(_ g: UIPanGestureRecognizer) {
            guard let view else { return }
            switch g.state {
            case .began:
                turntable.removeAction(forKey: "yaw")
                panStartYaw = turntable.simdEulerAngles.y
            case .changed:
                let dx = Float(g.translation(in: view).x)
                yaw = panStartYaw + dx / Float(max(view.bounds.width, 1)) * .pi * 1.4
                turntable.simdEulerAngles.y = yaw
            case .ended, .cancelled:
                // Sedikit inersia
                let v = Float(g.velocity(in: view).x) / Float(max(view.bounds.width, 1)) * 0.35
                setYaw(yaw + v, animated: true)
            default: break
            }
        }

        @objc private func handlePinch(_ g: UIPinchGestureRecognizer) {
            switch g.state {
            case .began: pinchStartZoom = zoom
            case .changed:
                zoom = min(1.35, max(0.55, pinchStartZoom / Float(g.scale)))
                updateCamera()
            default: break
            }
        }

        @objc private func handleDoubleTap(_ g: UITapGestureRecognizer) {
            zoom = 1
            SCNTransaction.begin()
            SCNTransaction.animationDuration = 0.4
            updateCamera()
            SCNTransaction.commit()
            setYaw(0, animated: true)
        }

        @objc private func handleTap(_ g: UITapGestureRecognizer) {
            guard let view, let model else { return }
            let point = g.location(in: view)
            let xray = lastState?.xray ?? false
            let hits = view.hitTest(point, options: [
                SCNHitTestOption.searchMode: SCNHitTestSearchMode.all.rawValue,
                SCNHitTestOption.ignoreHiddenNodes: true,
            ])
            for hit in hits {
                guard let name = hit.node.name, name != "floor" else { continue }
                if let tag = model.tagByNodeName[name] {
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                    onTapTag(tag)
                    return
                }
                // Dalam tampilan biasa, bodi yang tertutup menghalangi bagian di belakangnya.
                if !xray { return }
            }
        }
    }
}

/// Peta lingkungan sederhana (gradasi studio) untuk pantulan material PBR.
enum StudioEnvironment {
    private static var cached: UIImage?

    static func image() -> UIImage {
        if let cached { return cached }
        let size = CGSize(width: 512, height: 256)
        let renderer = UIGraphicsImageRenderer(size: size)
        let img = renderer.image { ctx in
            let cg = ctx.cgContext
            let colors = [UIColor(white: 0.95, alpha: 1).cgColor, UIColor(white: 0.35, alpha: 1).cgColor,
                          UIColor(white: 0.08, alpha: 1).cgColor, UIColor(white: 0.03, alpha: 1).cgColor] as CFArray
            let space = CGColorSpaceCreateDeviceRGB()
            if let grad = CGGradient(colorsSpace: space, colors: colors, locations: [0, 0.35, 0.55, 1]) {
                cg.drawLinearGradient(grad, start: .zero, end: CGPoint(x: 0, y: size.height), options: [])
            }
            // Panel lampu studio (softbox) dan pantulan hangat
            cg.setFillColor(UIColor(white: 1, alpha: 0.9).cgColor)
            cg.fill(CGRect(x: 60, y: 40, width: 120, height: 40))
            cg.fill(CGRect(x: 300, y: 30, width: 150, height: 30))
            cg.setFillColor(UIColor(red: 1, green: 0.55, blue: 0.2, alpha: 0.8).cgColor)
            cg.fill(CGRect(x: 200, y: 110, width: 90, height: 20))
        }
        cached = img
        return img
    }
}
