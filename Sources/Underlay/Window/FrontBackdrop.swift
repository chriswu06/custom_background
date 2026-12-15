import AppKit

/// What makes Front a solid thing in front of you: a tint over the blur with three soft lights in the season's colors, a band
/// behind the header with a line of light under it, and an edge. The background mode has none of it.
@MainActor
final class FrontBackdrop: NSView {
    static let radius: CGFloat = 16

    /// For a window that is all text: less of what is behind it shows.
    private let isFirm: Bool
    private let lights = (0..<3).map { _ in CAGradientLayer() }
    private let band = CAGradientLayer()
    private let line = CAGradientLayer()
    /// From the top to the end of the header.
    var bandHeight: CGFloat = 0 { didSet { if bandHeight != oldValue { needsLayout = true } } }
    var palette = GlassPalette.today { didSet { if palette != oldValue { needsDisplay = true } } }

    init(isFirm: Bool = false) {
        self.isFirm = isFirm
        super.init(frame: .zero)
        wantsLayer = true
        for light in lights {
            light.type = .radial
            layer?.addSublayer(light)
        }
        band.startPoint = CGPoint(x: 0.5, y: 1)
        band.endPoint = CGPoint(x: 0.5, y: 0)
        layer?.addSublayer(band)
        // It glows a little.
        line.shadowRadius = 5
        line.shadowOffset = .zero
        line.shadowOpacity = 0.9
        line.startPoint = CGPoint(x: 0, y: 0.5)
        line.endPoint = CGPoint(x: 1, y: 0.5)
        layer?.addSublayer(line)
        // Reduce Transparency is turned on or off.
        NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(accessibilityChanged),
                                                          name: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, object: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override var wantsUpdateLayer: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    @objc private func accessibilityChanged() { needsDisplay = true }

    override func updateLayer() {
        let isDark = effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
        let isPlain = NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency
        layer?.backgroundColor = isDark
            ? CGColor(srgbRed: 0.055, green: 0.06, blue: 0.14, alpha: isPlain ? 0.92 : isFirm ? 0.56 : 0.46)
            : CGColor(srgbRed: 0.975, green: 0.975, blue: 0.995, alpha: isPlain ? 0.94 : isFirm ? 0.58 : 0.48)
        // The lights: strong enough to color the glass, too soft to compete with what is on it.
        let strength: CGFloat = isPlain ? 0 : isDark ? 0.5 : 0.36
        for (light, color) in zip(lights, palette.lights) {
            light.colors = [color.withAlphaComponent(strength).cgColor, color.withAlphaComponent(strength * 0.4).cgColor, color.withAlphaComponent(0).cgColor]
            light.locations = [0, 0.45, 1]
        }
        band.colors = isDark ? [CGColor(gray: 1, alpha: 0.09), CGColor(gray: 1, alpha: 0.035)] : [CGColor(gray: 1, alpha: 0.62), CGColor(gray: 1, alpha: 0.34)]
        let glow: CGFloat = isDark ? 0.95 : 0.85
        line.colors = [palette.lights[0], palette.lights[1], palette.lights[2]].map { $0.withAlphaComponent(glow).cgColor }
            + [palette.lights[2].withAlphaComponent(glow * 0.3).cgColor]
        line.shadowColor = palette.lights[1].withAlphaComponent(isDark ? 0.9 : 0.6).cgColor
    }

    override func layout() {
        super.layout()
        line.isHidden = bandHeight == 0
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let size = bounds.size, reach = max(size.width, size.height) * 0.75
        // Upper left, right, lower right; each a circle that fades out.
        let places = [CGPoint(x: size.width * 0.08, y: size.height * 0.95), CGPoint(x: size.width * 0.98, y: size.height * 0.62),
                      CGPoint(x: size.width * 0.62, y: size.height * 0.02)]
        for (light, place) in zip(lights, places) {
            light.frame = CGRect(x: place.x - reach / 2, y: place.y - reach / 2, width: reach, height: reach)
            light.startPoint = CGPoint(x: 0.5, y: 0.5)
            light.endPoint = CGPoint(x: 1, y: 1)
        }
        band.frame = CGRect(x: 0, y: size.height - bandHeight, width: size.width, height: bandHeight)
        line.frame = CGRect(x: 0, y: size.height - bandHeight - 2, width: size.width, height: 2)
        CATransaction.commit()
    }
}

/// The overlay's outline, over everything in it: brighter where the light falls on it.
@MainActor
final class FrontEdge: NSView {
    private let rim = CAGradientLayer()
    private let shape = CAShapeLayer()
    private let radius: CGFloat

    init(radius: CGFloat = FrontBackdrop.radius) {
        self.radius = radius
        super.init(frame: .zero)
        wantsLayer = true
        shape.fillColor = nil
        shape.strokeColor = CGColor(gray: 0, alpha: 1)
        shape.lineWidth = 1.5
        rim.mask = shape
        layer?.addSublayer(rim)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override var wantsUpdateLayer: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func updateLayer() {
        let isDark = effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
        // From the top down.
        rim.colors = isDark
            ? [CGColor(gray: 1, alpha: 0.5), CGColor(gray: 1, alpha: 0.16), CGColor(gray: 1, alpha: 0.26)]
            : [CGColor(gray: 1, alpha: 0.95), CGColor(gray: 0, alpha: 0.14), CGColor(gray: 0, alpha: 0.22)]
        rim.locations = [0, 0.4, 1]
        rim.startPoint = CGPoint(x: 0.5, y: 1)
        rim.endPoint = CGPoint(x: 0.5, y: 0)
    }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        rim.frame = bounds
        shape.frame = bounds
        shape.path = CGPath(roundedRect: bounds.insetBy(dx: 0.75, dy: 0.75), cornerWidth: radius - 0.75, cornerHeight: radius - 0.75, transform: nil)
        CATransaction.commit()
    }
}
