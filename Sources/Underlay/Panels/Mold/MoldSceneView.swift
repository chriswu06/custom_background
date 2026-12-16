import AppKit
import SceneKit
import UnderlayCore

/// The clay on its turntable in Clay's bedroom, and the gestures that sculpt it. Until the bedroom is modeled in Blender, a wall,
/// a window, a desk and a bed of plain shapes stand in for it.
///
/// Drag on the clay to push it in, with ⌥ to pinch a point out, with ⇧ to stretch a side; drag beside it, scroll sideways or use
/// ← and → to spin the turntable.
@MainActor
final class MoldSceneView: SCNView {
    /// Where strokes go.
    var sculpt: (MoldStroke) -> Void = { _ in }
    /// The tool for a drag without ⌥ or ⇧.
    var tool: MoldStroke.Tool = .push
    var isSculpting = false
    var reduceMotion = false

    private let turntable = SCNNode()
    private let clayNode = SCNNode()
    private let targetNode = SCNNode()
    private let cameraNode = SCNNode()
    private var spin: CGFloat = 0
    private var drawnChanges = -1
    private var drawnTarget: MoldShapeID?
    private var drawnRound: Date?
    private var spinsAskedFor = 0

    private enum Drag {
        case spin(lastX: CGFloat)
        case push(lastPoint: CGPoint)
        /// The point of the clay being pulled, in cells as `MoldGrid` counts them.
        case pull(MoldStroke.Tool, grip: SIMD3<Float>, depth: CGFloat)
    }

    private var drag: Drag?

    override init(frame: NSRect, options: [String: Any]? = nil) {
        super.init(frame: frame, options: options)
        scene = Self.makeRoom(turntable: turntable, clay: clayNode, target: targetNode, camera: cameraNode)
        pointOfView = cameraNode
        antialiasingMode = .multisampling4X
        backgroundColor = NSColor(srgbRed: 0.93, green: 0.88, blue: 0.82, alpha: 1)
        allowsCameraControl = false
        rendersContinuously = false
        isPlaying = false
        setAccessibilityLabel("Clay on a turntable")
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    // MARK: What is drawn

    /// Draws the clay again when it has changed, and the target when the round is a new one.
    func show(_ round: MoldRound?, changes: Int, showsTarget: Bool) {
        if round?.started != drawnRound || round?.shape != drawnTarget {
            drawnRound = round?.started
            drawnTarget = round?.shape
            targetNode.geometry = round.flatMap { Self.geometry(MoldMesh($0.target), material: Self.targetMaterial) }
            drawnChanges = -1
        }
        if changes != drawnChanges {
            drawnChanges = changes
            clayNode.geometry = round.flatMap { Self.geometry(MoldMesh($0.clay), material: Self.clayMaterial) }
        }
        targetNode.isHidden = !showsTarget
    }

    /// Turns the turntable an eighth for each step the arrow keys asked for since last time.
    func spin(to steps: Int) {
        defer { spinsAskedFor = steps }
        guard steps != spinsAskedFor else { return }
        turn(by: CGFloat(steps - spinsAskedFor) * .pi / 4, animated: !reduceMotion)
    }

    private func turn(by angle: CGFloat, animated: Bool) {
        spin += angle
        SCNTransaction.begin()
        SCNTransaction.animationDuration = animated ? 0.25 : 0
        turntable.eulerAngles.y = spin
        SCNTransaction.commit()
    }

    private static func geometry(_ mesh: MoldMesh, material: SCNMaterial) -> SCNGeometry? {
        guard !mesh.isEmpty else { return nil }
        let vertices = SCNGeometrySource(vertices: mesh.positions.map { SCNVector3(CGFloat($0.x), CGFloat($0.y), CGFloat($0.z)) })
        let normals = SCNGeometrySource(normals: mesh.normals.map { SCNVector3(CGFloat($0.x), CGFloat($0.y), CGFloat($0.z)) })
        let element = SCNGeometryElement(indices: mesh.indices, primitiveType: .triangles)
        let geometry = SCNGeometry(sources: [vertices, normals], elements: [element])
        geometry.materials = [material]
        return geometry
    }

    private static let clayMaterial: SCNMaterial = {
        let material = SCNMaterial()
        material.lightingModel = .physicallyBased
        material.diffuse.contents = NSColor(srgbRed: 0.86, green: 0.47, blue: 0.36, alpha: 1)
        material.roughness.contents = 0.85
        material.metalness.contents = 0
        return material
    }()

    private static let targetMaterial: SCNMaterial = {
        let material = SCNMaterial()
        material.lightingModel = .constant
        material.diffuse.contents = NSColor(srgbRed: 0.35, green: 0.62, blue: 1, alpha: 1)
        material.transparency = 0.22
        material.writesToDepthBuffer = false
        material.isDoubleSided = false
        return material
    }()

    // MARK: The room

    private static func makeRoom(turntable: SCNNode, clay: SCNNode, target: SCNNode, camera: SCNNode) -> SCNScene {
        let scene = SCNScene()
        let root = scene.rootNode
        func box(_ w: CGFloat, _ h: CGFloat, _ l: CGFloat, _ color: NSColor, at position: SCNVector3, chamfer: CGFloat = 0) -> SCNNode {
            let shape = SCNBox(width: w, height: h, length: l, chamferRadius: chamfer)
            let material = SCNMaterial()
            material.diffuse.contents = color
            material.lightingModel = .lambert
            shape.materials = [material]
            let node = SCNNode(geometry: shape)
            node.position = position
            root.addChildNode(node)
            return node
        }
        func color(_ value: UInt32) -> NSColor {
            NSColor(srgbRed: CGFloat(value >> 16 & 0xFF) / 255, green: CGFloat(value >> 8 & 0xFF) / 255, blue: CGFloat(value & 0xFF) / 255, alpha: 1)
        }
        // The back wall, the floor, a window with sky in it, the desk the turntable is on, and the end of the bed.
        _ = box(400, 160, 2, color(0xE9DCCB), at: SCNVector3(0, 40, -70))
        _ = box(400, 2, 300, color(0xB98A63), at: SCNVector3(0, -42, 60))
        let window = box(56, 40, 1, color(0xA9D4F5), at: SCNVector3(-58, 34, -68.5))
        window.geometry?.firstMaterial?.emission.contents = color(0x7FB6E6)
        _ = box(60, 3, 1.5, color(0xFFFFFF), at: SCNVector3(-58, 13, -68))
        _ = box(120, 4, 70, color(0x8C5A3C), at: SCNVector3(0, -4, 0), chamfer: 1)
        _ = box(4, 38, 4, color(0x6E4630), at: SCNVector3(-54, -25, -28))
        _ = box(4, 38, 4, color(0x6E4630), at: SCNVector3(54, -25, -28))
        _ = box(80, 24, 120, color(0x5B7DB1), at: SCNVector3(110, -30, -10), chamfer: 4)
        _ = box(60, 10, 30, color(0xF4F1EA), at: SCNVector3(110, -14, -50), chamfer: 4)

        // The turntable: a plate on a short stand, its top at 0.
        root.addChildNode(turntable)
        let plate = SCNCylinder(radius: 22, height: 1.6)
        plate.radialSegmentCount = 72
        let plateMaterial = SCNMaterial()
        plateMaterial.diffuse.contents = color(0xF2EEE8)
        plateMaterial.lightingModel = .lambert
        plate.materials = [plateMaterial]
        let plateNode = SCNNode(geometry: plate)
        plateNode.position = SCNVector3(0, -0.8, 0)
        turntable.addChildNode(plateNode)
        let stand = SCNCylinder(radius: 7, height: 0.6)
        stand.materials = [plateMaterial]
        let standNode = SCNNode(geometry: stand)
        standNode.position = SCNVector3(0, -1.9, 0)
        root.addChildNode(standNode)

        // Cells to the turntable's units: the grid's middle on the turntable's middle, its floor on the plate.
        for node in [clay, target] {
            node.position = SCNVector3(-MoldGrid.middle, -(Double(MoldGrid.floor) - 0.5), -MoldGrid.middle)
            turntable.addChildNode(node)
        }
        target.renderingOrder = 10

        camera.camera = SCNCamera()
        camera.camera?.fieldOfView = 38
        camera.camera?.zNear = 1
        camera.camera?.zFar = 1000
        camera.position = SCNVector3(0, 36, 84)
        camera.look(at: SCNVector3(0, 11, 0))
        root.addChildNode(camera)

        let ambient = SCNNode()
        ambient.light = SCNLight()
        ambient.light?.type = .ambient
        ambient.light?.intensity = 420
        root.addChildNode(ambient)
        let sun = SCNNode()
        sun.light = SCNLight()
        sun.light?.type = .directional
        sun.light?.intensity = 900
        sun.light?.castsShadow = true
        sun.light?.shadowMode = .deferred
        sun.light?.shadowColor = NSColor(white: 0, alpha: 0.35)
        sun.eulerAngles = SCNVector3(-1.0, -0.5, 0)
        root.addChildNode(sun)
        let fill = SCNNode()
        fill.light = SCNLight()
        fill.light?.type = .omni
        fill.light?.intensity = 300
        fill.position = SCNVector3(40, 40, 60)
        root.addChildNode(fill)
        return scene
    }

    // MARK: Gestures

    override var acceptsFirstResponder: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func mouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        guard isSculpting, let hit = clayHit(at: point) else {
            drag = .spin(lastX: point.x)
            return
        }
        let flags = event.modifierFlags
        let pulled: MoldStroke.Tool? = flags.contains(.option) ? .pinch : flags.contains(.shift) ? .stretch : (tool == .push ? nil : tool)
        if let pulled {
            drag = .pull(pulled, grip: hit.cell, depth: CGFloat(projectPoint(hit.world).z))
        } else {
            drag = .push(lastPoint: point)
            press(hit)
        }
    }

    override func mouseDragged(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        switch drag {
        case .spin(let lastX):
            turn(by: (point.x - lastX) * 0.012, animated: false)
            drag = .spin(lastX: point.x)
        case .push(let last):
            // A press for every few points the pointer moves over the clay.
            guard hypot(point.x - last.x, point.y - last.y) >= 3 else { return }
            drag = .push(lastPoint: point)
            if isSculpting, let hit = clayHit(at: point) { press(hit) }
        case .pull(let tool, let grip, let depth):
            guard isSculpting else { return }
            let world = unprojectPoint(SCNVector3(point.x, point.y, depth))
            let cell = clayNode.convertPosition(world, from: nil)
            let to = SIMD3<Float>(Float(cell.x), Float(cell.y), Float(cell.z))
            var from = grip
            // Long moves go in steps no longer than a stroke takes.
            let move = (to - from) * 16
            let steps = max(1, Int((simd_length(move) / Float(MoldStroke.longestMove)).rounded(.up)))
            for _ in 0..<steps {
                let step = move / Float(steps)
                sculpt(Self.stroke(tool, at: from, move: step))
                from += step / 16
            }
            drag = .pull(tool, grip: from, depth: depth)
        case nil:
            break
        }
    }

    override func mouseUp(with event: NSEvent) { drag = nil }

    override func scrollWheel(with event: NSEvent) {
        guard abs(event.scrollingDeltaX) > abs(event.scrollingDeltaY) else { return super.scrollWheel(with: event) }
        turn(by: event.scrollingDeltaX * (event.hasPreciseScrollingDeltas ? 0.01 : 0.1), animated: false)
    }

    override func rotate(with event: NSEvent) {
        turn(by: CGFloat(-event.rotation) * .pi / 180, animated: false)
    }

    /// Pushes the clay in under the pointer, a little under a cell at a time.
    private func press(_ hit: (cell: SIMD3<Float>, normal: SIMD3<Float>, world: SCNVector3)) {
        sculpt(Self.stroke(.push, at: hit.cell, move: -hit.normal * 12))
    }

    private static func stroke(_ tool: MoldStroke.Tool, at cell: SIMD3<Float>, move: SIMD3<Float>) -> MoldStroke {
        // Into whole sixteenths here, so everything after is the same on every system.
        MoldStroke(tool: tool, x: Int((cell.x * 16).rounded()), y: Int((cell.y * 16).rounded()), z: Int((cell.z * 16).rounded()),
                   dx: Int(move.x.rounded()), dy: Int(move.y.rounded()), dz: Int(move.z.rounded()))
    }

    /// Where the pointer meets the clay: in cells, the surface's outward direction there, and in the room.
    private func clayHit(at point: CGPoint) -> (cell: SIMD3<Float>, normal: SIMD3<Float>, world: SCNVector3)? {
        guard clayNode.geometry != nil,
              let hit = hitTest(point, options: [.rootNode: clayNode, .searchMode: SCNHitTestSearchMode.closest.rawValue, .ignoreHiddenNodes: true]).first
        else { return nil }
        let cell = hit.localCoordinates, normal = hit.localNormal
        let n = SIMD3<Float>(Float(normal.x), Float(normal.y), Float(normal.z))
        return (SIMD3<Float>(Float(cell.x), Float(cell.y), Float(cell.z)), simd_length(n) > 0 ? simd_normalize(n) : SIMD3<Float>(0, 1, 0), hit.worldCoordinates)
    }
}
