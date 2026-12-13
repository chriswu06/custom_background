import AppKit
import UnderlayCore

/// Draws the graph, and follows the mouse: drag to move, scroll or pinch to zoom, click a dot for its
/// coordinates, drag on a curve to trace it.
final class GraphView: NSView {
    var scene = GraphScene() {
        didSet {
            needsDisplay = true
            setAccessibilityLabel(scene.description)
        }
    }

    private let model: CalculatorModel
    /// What the mouse went down on.
    private var drag = Drag.none
    /// The curves as drawn last, to find the one that was clicked.
    private var drawn: [(curve: GraphCurve, segments: [[CGPoint]])] = []

    private enum Drag {
        case none
        case pan(from: CGPoint)
        case trace(UUID)
        /// A dot; nothing happens before the mouse moves or comes up.
        case dot(GraphDot, at: CGPoint)
    }

    init(model: CalculatorModel) {
        self.model = model
        super.init(frame: .zero)
        wantsLayer = true
        layerContentsRedrawPolicy = .onSetNeedsDisplay
        setAccessibilityElement(true)
        setAccessibilityRole(.image)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("not used") }

    override var isFlipped: Bool { true }
    override var mouseDownCanMoveWindow: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func setFrameSize(_ size: NSSize) {
        super.setFrameSize(size)
        needsDisplay = true
        // Not during SwiftUI's layout, which this would change.
        Task { self.model.graphSize = self.bounds.size }
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        needsDisplay = true
    }

    // MARK: Drawing

    override func draw(_ dirtyRect: NSRect) {
        guard let context = NSGraphicsContext.current?.cgContext, bounds.width > 1, bounds.height > 1 else { return }
        NSColor.textBackgroundColor.withAlphaComponent(0.55).setFill()
        bounds.fill()
        GraphGrid(viewport: scene.viewport, size: bounds.size).draw(in: context)

        let sampler = CurveSampler(viewport: scene.viewport, size: bounds.size)
        drawn = scene.curves.map { ($0, sampler.segments(of: $0.program)) }
        context.setLineWidth(2.25)
        context.setLineJoin(.round)
        context.setLineCap(.round)
        for (curve, segments) in drawn {
            context.setStrokeColor(CurveColor[curve.color].cgColor)
            for segment in segments { context.addLines(between: segment) }
            context.strokePath()
        }

        for dot in scene.dots { draw(dot, radius: 3.5, isHollow: true, in: context) }
        for point in scene.points { draw(point, radius: 5, isHollow: false, in: context) }
        for (dot, _) in scene.labels where !dot.kinds.isEmpty { draw(dot, radius: 4.5, isHollow: false, in: context) }
        if let trace = scene.trace { draw(trace.dot, radius: 5, isHollow: false, in: context) }
        for (dot, text) in scene.labels { draw(text, beside: dot) }
        if let trace = scene.trace { draw(trace.text, beside: trace.dot) }
    }

    private func position(_ dot: GraphDot) -> CGPoint { scene.viewport.position(of: dot.point, in: bounds.size) }

    private func draw(_ dot: GraphDot, radius: CGFloat, isHollow: Bool, in context: CGContext) {
        let center = position(dot)
        guard bounds.insetBy(dx: -10, dy: -10).contains(center) else { return }
        let circle = CGRect(x: center.x - radius, y: center.y - radius, width: 2 * radius, height: 2 * radius)
        let color = CurveColor[dot.color]
        context.setFillColor((isHollow ? NSColor.textBackgroundColor : color).cgColor)
        context.setStrokeColor((isHollow ? color : NSColor.textBackgroundColor).cgColor)
        context.setLineWidth(1.5)
        context.addEllipse(in: circle)
        context.drawPath(using: .fillStroke)
    }

    /// In a box above the dot, or wherever it fits.
    private func draw(_ text: String, beside dot: GraphDot) {
        let center = position(dot)
        guard bounds.contains(center) else { return }
        let string = NSAttributedString(string: text, attributes: [
            .font: NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .medium), .foregroundColor: NSColor.labelColor,
        ])
        let size = string.size()
        var box = CGRect(x: center.x + 8, y: center.y - size.height - 14, width: size.width + 12, height: size.height + 6)
        if box.maxX > bounds.maxX - 4 { box.origin.x = center.x - 8 - box.width }
        if box.minX < 4 { box.origin.x = 4 }
        if box.minY < 4 { box.origin.y = center.y + 8 }
        let path = NSBezierPath(roundedRect: box, xRadius: 5, yRadius: 5)
        NSColor.windowBackgroundColor.withAlphaComponent(0.92).setFill()
        path.fill()
        CurveColor[dot.color].withAlphaComponent(0.6).setStroke()
        path.stroke()
        string.draw(at: CGPoint(x: box.minX + 6, y: box.minY + 3))
    }

    // MARK: Mouse

    override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(nil) // typing ends
        let place = convert(event.locationInWindow, from: nil)
        if let dot = dot(near: place) {
            drag = .dot(dot, at: place)
        } else if let line = curve(near: place) {
            drag = .trace(line)
            trace(line, at: place)
        } else {
            model.trace = nil
            drag = .pan(from: place)
        }
    }

    override func mouseDragged(with event: NSEvent) {
        let place = convert(event.locationInWindow, from: nil)
        switch drag {
        case .none: break
        case .pan(let last):
            model.viewport.pan(by: CGSize(width: place.x - last.x, height: place.y - last.y))
            drag = .pan(from: place)
        case .trace(let line):
            trace(line, at: place)
        case .dot(let dot, let start):
            guard hypot(place.x - start.x, place.y - start.y) > 3 else { return }
            if dot.kinds.isEmpty { // the user's own point lies on no curve
                drag = .pan(from: start)
            } else {
                drag = .trace(dot.lines[0])
            }
            mouseDragged(with: event)
        }
    }

    override func mouseUp(with event: NSEvent) {
        if case .dot(let dot, _) = drag { model.toggleLabel(dot) }
        drag = .none
    }

    private func trace(_ line: UUID, at place: CGPoint) {
        let x = min(max(place.x, 0), bounds.width)
        model.trace = GraphTrace(line: line, x: model.viewport.point(at: CGPoint(x: x, y: 0), in: bounds.size).x)
    }

    private func dot(near place: CGPoint) -> GraphDot? {
        (scene.points + scene.dots).map { ($0, distance(position($0), place)) }
            .filter { $0.1 <= 9 }
            .min { $0.1 < $1.1 }?.0
    }

    private func distance(_ a: CGPoint, _ b: CGPoint) -> CGFloat { hypot(a.x - b.x, a.y - b.y) }

    private func curve(near place: CGPoint) -> UUID? {
        let reach: CGFloat = 7
        var nearest: (line: UUID, distance: CGFloat)?
        for (curve, segments) in drawn {
            for segment in segments {
                for (a, b) in zip(segment, segment.dropFirst()) where b.x >= place.x - reach && a.x <= place.x + reach {
                    let distance = distance(from: place, toLine: a, b)
                    if distance <= reach, distance < nearest?.distance ?? .infinity { nearest = (curve.line, distance) }
                }
            }
        }
        return nearest?.line
    }

    private func distance(from place: CGPoint, toLine a: CGPoint, _ b: CGPoint) -> CGFloat {
        let (dx, dy) = (b.x - a.x, b.y - a.y)
        let length = dx * dx + dy * dy
        let along = length == 0 ? 0 : min(max(((place.x - a.x) * dx + (place.y - a.y) * dy) / length, 0), 1)
        return distance(place, CGPoint(x: a.x + along * dx, y: a.y + along * dy))
    }

    // MARK: Zoom

    override func scrollWheel(with event: NSEvent) {
        // With ⇧ a mouse wheel scrolls sideways.
        let delta = event.scrollingDeltaY != 0 ? event.scrollingDeltaY : event.scrollingDeltaX
        guard delta != 0 else { return }
        zoom(by: exp(delta * (event.hasPreciseScrollingDeltas ? 0.006 : 0.06)), event)
    }

    override func magnify(with event: NSEvent) { zoom(by: 1 + event.magnification, event) }

    private func zoom(by factor: Double, _ event: NSEvent) {
        let axes: GraphViewport.Axes = event.modifierFlags.contains(.option) ? .x : event.modifierFlags.contains(.shift) ? .y : .both
        model.viewport.zoom(by: factor, axes: axes, around: convert(event.locationInWindow, from: nil), in: bounds.size)
    }
}
