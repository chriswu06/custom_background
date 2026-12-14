import AppKit

/// What makes Front a solid thing in front of you: a tint over the blur, a band behind the header, and an edge. The
/// background mode has none of it.
@MainActor
final class FrontBackdrop: NSView {
    static let radius: CGFloat = 14

    /// For a window that is all text: less of what is behind it shows.
    private let isFirm: Bool
    private let band = CALayer()
    private let line = CALayer()
    /// From the top to the end of the header.
    var bandHeight: CGFloat = 0 { didSet { if bandHeight != oldValue { needsLayout = true } } }

    init(isFirm: Bool = false) {
        self.isFirm = isFirm
        super.init(frame: .zero)
        wantsLayer = true
        layer?.addSublayer(band)
        layer?.addSublayer(line)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override var wantsUpdateLayer: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func updateLayer() {
        let isDark = effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
        layer?.backgroundColor = isDark ? CGColor(srgbRed: 0.09, green: 0.10, blue: 0.13, alpha: isFirm ? 0.5 : 0.4) : CGColor(srgbRed: 0.97, green: 0.975, blue: 0.99, alpha: isFirm ? 0.54 : 0.44)
        band.backgroundColor = isDark ? CGColor(gray: 1, alpha: 0.055) : CGColor(gray: 1, alpha: 0.5)
        line.backgroundColor = isDark ? CGColor(gray: 1, alpha: 0.13) : CGColor(gray: 0, alpha: 0.13)
    }

    override func layout() {
        super.layout()
        line.isHidden = bandHeight == 0
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        band.frame = CGRect(x: 0, y: bounds.height - bandHeight, width: bounds.width, height: bandHeight)
        line.frame = CGRect(x: 0, y: bounds.height - bandHeight - 1, width: bounds.width, height: 1)
        CATransaction.commit()
    }
}

/// The overlay's outline, over everything in it.
@MainActor
final class FrontEdge: NSView {
    init(radius: CGFloat = FrontBackdrop.radius) {
        super.init(frame: .zero)
        wantsLayer = true
        layer?.cornerRadius = radius
        layer?.borderWidth = 1
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override var wantsUpdateLayer: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func updateLayer() {
        let isDark = effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
        layer?.borderColor = isDark ? CGColor(gray: 1, alpha: 0.24) : CGColor(gray: 0, alpha: 0.2)
    }
}
