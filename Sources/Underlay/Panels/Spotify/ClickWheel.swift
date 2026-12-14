import AppKit
import SwiftUI
import UnderlayCore

/// The wheel: dragging around the ring or scrolling turns it, and its four sides and center are buttons.
struct ClickWheel: View {
    let model: SpotifyModel
    let diameter: CGFloat
    let season: Season?
    @Environment(\.colorScheme) private var scheme
    @State private var pressed: WheelPart?

    private var geometry: WheelGeometry { WheelGeometry(diameter: diameter) }

    var body: some View {
        let middle = (geometry.centerDiameter + geometry.ringWidth) / 2 - 3
        ZStack {
            Circle().fill(LinearGradient(colors: scheme == .dark ? [.black.opacity(0.5), .black.opacity(0.26)] : [.white, .white.opacity(0.6)],
                                         startPoint: .top, endPoint: .bottom))
                .shadow(color: .black.opacity(scheme == .dark ? 0.3 : 0.12), radius: 8, y: 3)
            Circle().strokeBorder(LinearGradient(colors: scheme == .dark ? [.white.opacity(0.12), .white.opacity(0.28)] : [.white, .black.opacity(0.16)],
                                                 startPoint: .top, endPoint: .bottom))
            WheelTicks(fraction: model.wheelFraction, colors: season?.ticks(isDark: scheme == .dark).map { Color(rgb: $0) } ?? [.primary.opacity(0.85)])
            label(.menu) { Text("MENU").font(.system(size: 11, weight: .bold)).tracking(0.5) }.offset(y: -middle)
            label(.next) { Image(systemName: "forward.end.fill") }.offset(x: middle)
            label(.playPause) { Image(systemName: "playpause.fill") }.offset(y: middle)
            label(.previous) { Image(systemName: "backward.end.fill") }.offset(x: -middle)
            Circle().fill(LinearGradient(colors: scheme == .dark ? [.white.opacity(0.22), .white.opacity(0.1)] : [Color(white: 0.96), Color(white: 0.86)],
                                         startPoint: .top, endPoint: .bottom))
                .overlay { Circle().fill(.primary.opacity(pressed == .center ? 0.14 : 0)) }
                .overlay { Circle().strokeBorder(.primary.opacity(0.12)) }
                .frame(width: geometry.centerDiameter, height: geometry.centerDiameter)
            WheelInput(model: model, geometry: geometry, pressed: $pressed)
        }
        .frame(width: diameter, height: diameter)
        .help("Drag around the ring or scroll to choose. The center opens what is selected.")
    }

    private func label(_ part: WheelPart, @ViewBuilder content: () -> some View) -> some View {
        content().font(.system(size: 14)).foregroundStyle(.primary.opacity(pressed == part ? 1 : 0.65)).accessibilityHidden(true)
    }
}

/// Marks around the edge, lit as far as the wheel is turned, in the colors of the season: the volume, or the place in the list.
private struct WheelTicks: View {
    let fraction: Double?
    let colors: [Color]
    private static let count = 48

    var body: some View {
        Canvas { context, size in
            let radius = size.width / 2 - 5
            let lit = fraction.map { Int(($0 * Double(Self.count)).rounded()) } ?? 0
            for index in 0..<Self.count {
                let angle = Double(index) / Double(Self.count) * 2 * .pi
                var tick = Path()
                tick.move(to: CGPoint(x: size.width / 2 + sin(angle) * radius, y: size.height / 2 - cos(angle) * radius))
                tick.addLine(to: CGPoint(x: size.width / 2 + sin(angle) * (radius - 4), y: size.height / 2 - cos(angle) * (radius - 4)))
                context.stroke(tick, with: .color(index < lit ? colors[index % colors.count] : .primary.opacity(0.16)),
                               style: StrokeStyle(lineWidth: index < lit ? 2.2 : 1.5, lineCap: .round))
            }
        }
        .accessibilityHidden(true)
    }
}

private struct WheelInput: NSViewRepresentable {
    let model: SpotifyModel
    let geometry: WheelGeometry
    @Binding var pressed: WheelPart?

    func makeNSView(context: Context) -> WheelInputView { WheelInputView(model: model, geometry: geometry) }

    func updateNSView(_ view: WheelInputView, context: Context) {
        view.geometry = geometry
        view.showPressed = { pressed = $0 }
    }
}

/// Takes the mouse, the trackpad and VoiceOver.
private final class WheelInputView: NSView {
    private let model: SpotifyModel
    var geometry: WheelGeometry { didSet { if geometry != oldValue { placeElements() } } }
    var showPressed: (WheelPart?) -> Void = { _ in }

    private var turn: WheelTurn?
    private var scroll = WheelScroll()
    private var part: WheelPart?
    private var start = CGPoint.zero
    private var elements: [WheelElement] = []

    init(model: SpotifyModel, geometry: WheelGeometry) {
        self.model = model
        self.geometry = geometry
        super.init(frame: .zero)
        elements = [WheelElement(model: model, part: nil, parent: self)]
            + [.center, .menu, .previous, .playPause, .next].map { WheelElement(model: model, part: $0, parent: self) }
        setAccessibilityRole(.group)
        setAccessibilityLabel("Click wheel")
        setAccessibilityElement(true)
        setAccessibilityChildren(elements)
        placeElements()
    }

    required init?(coder: NSCoder) { nil }

    override var isFlipped: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override var mouseDownCanMoveWindow: Bool { false }

    /// The corners around the circle belong to what is behind it.
    override func hitTest(_ point: NSPoint) -> NSView? {
        guard let superview, geometry.part(at: convert(point, from: superview)) != nil else { return nil }
        return self
    }

    override func mouseDown(with event: NSEvent) {
        start = convert(event.locationInWindow, from: nil)
        part = geometry.part(at: start)
        turn = part == .center ? nil : WheelTurn(start: start, in: geometry)
        showPressed(part)
    }

    override func mouseDragged(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        if let steps = turn?.move(to: point, in: geometry), steps != 0 {
            letGo()
            turnWheel(steps)
        } else if hypot(point.x - start.x, point.y - start.y) > 10 {
            letGo() // a drag, not a press
        }
    }

    override func mouseUp(with event: NSEvent) {
        if let part { model.press(part) }
        letGo()
        turn = nil
    }

    private func letGo() {
        guard part != nil else { return }
        part = nil
        showPressed(nil)
    }

    override func scrollWheel(with event: NSEvent) {
        if event.phase == .began { scroll.reset() }
        var amount = -event.scrollingDeltaY // lists go the way the content goes
        if model.screen == .nowPlaying {
            // Louder is up, whichever way the user's content scrolls.
            guard event.momentumPhase.isEmpty else { return }
            if !event.isDirectionInvertedFromDevice { amount = -amount }
        }
        let steps = scroll.add(amount, isPrecise: event.hasPreciseScrollingDeltas)
        if steps != 0 { turnWheel(steps) }
    }

    private func turnWheel(_ steps: Int) {
        let before = model.wheelFraction
        model.turn(steps)
        // A soft click for every step, and none at the end of a list.
        if model.wheelFraction != before { NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now) }
    }

    private func placeElements() {
        let size = geometry.diameter, center = geometry.centerDiameter, ring = geometry.ringWidth
        for element in elements {
            let frame = switch element.part {
            case nil: CGRect(x: 0, y: 0, width: size, height: size)
            case .center: CGRect(x: ring, y: ring, width: center, height: center)
            case .menu: CGRect(x: ring, y: 0, width: center, height: ring)
            case .playPause: CGRect(x: ring, y: size - ring, width: center, height: ring)
            case .previous: CGRect(x: 0, y: ring, width: ring, height: center)
            case .next: CGRect(x: size - ring, y: ring, width: ring, height: center)
            }
            element.setAccessibilityFrameInParentSpace(frame)
        }
    }
}

/// One of the wheel's buttons for VoiceOver, or the wheel itself, which is adjusted.
private final class WheelElement: NSAccessibilityElement {
    let part: WheelPart?
    private let model: SpotifyModel

    init(model: SpotifyModel, part: WheelPart?, parent: NSView) {
        self.model = model
        self.part = part
        super.init()
        setAccessibilityParent(parent)
        setAccessibilityRole(part == nil ? .incrementor : .button)
        let label = switch part {
        case nil: "Wheel"
        case .center: "Select"
        case .menu: "Menu, back"
        case .previous: "Previous"
        case .playPause: "Play or pause"
        case .next: "Next"
        }
        setAccessibilityLabel(label)
    }

    override func accessibilityValue() -> Any? { part == nil ? MainActor.assumeIsolated { [model] in model.wheelValue } : nil }
    override func accessibilityPerformIncrement() -> Bool { turn(1) }
    override func accessibilityPerformDecrement() -> Bool { turn(-1) }

    override func accessibilityPerformPress() -> Bool {
        guard let part else { return false }
        MainActor.assumeIsolated { [model] in model.press(part) }
        return true
    }

    private func turn(_ steps: Int) -> Bool {
        guard part == nil else { return false }
        MainActor.assumeIsolated { [model] in model.turn(steps) }
        NSAccessibility.post(element: self, notification: .valueChanged)
        return true
    }
}
