import AppKit
import UnderlayCore

/// The small things of the season resting on the top edge of the window: a few heaps of snow, blossoms, drops of dew or leaves.
/// They stand still, take no clicks, and VoiceOver doesn't know them.
@MainActor
final class WindowRimView: NSView {
    static let height = CGFloat(WindowRim.rise + WindowRim.hang)

    var season: Season? { didSet { if season != oldValue { isHidden = season == nil; needsDisplay = true } } }

    override init(frame: NSRect) {
        super.init(frame: frame)
        isHidden = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override var isFlipped: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
    override func isAccessibilityElement() -> Bool { false }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        needsDisplay = true
    }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        needsDisplay = true
    }

    private var isDark: Bool { effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua }

    override func draw(_ dirtyRect: NSRect) {
        guard let season, let context = NSGraphicsContext.current?.cgContext else { return }
        let rim = WindowRim(season: season, width: bounds.width, corner: FrontBackdrop.radius)
        let edge = CGFloat(WindowRim.rise)
        for piece in rim.pieces {
            context.saveGState()
            switch season {
            case .winter: snow(piece, edge: edge, in: context)
            case .spring: blossom(piece, edge: edge, in: context)
            case .summer: dew(piece, edge: edge, in: context)
            case .fall: leaf(piece, edge: edge, in: context)
            }
            context.restoreGState()
        }
    }

    /// A soft shadow under each piece, so it reads on a light desktop as well as on a dark one.
    private func shade(_ context: CGContext, strength: CGFloat = 1) {
        context.setShadow(offset: CGSize(width: 0, height: -0.6), blur: 1.6,
                          color: NSColor.black.withAlphaComponent((isDark ? 0.45 : 0.28) * strength).cgColor)
    }

    // MARK: Winter

    /// A low heap, highest a little off its middle, that drapes over the edge and has an icicle or two under it.
    private func snow(_ piece: WindowRim.Piece, edge: CGFloat, in context: CGContext) {
        let width = CGFloat(piece.width), height = CGFloat(piece.height)
        let left = CGFloat(piece.x) - width / 2, right = left + width
        let peak = left + width * (0.38 + 0.24 * CGFloat(piece.variety))
        let path = CGMutablePath()
        path.move(to: CGPoint(x: left, y: edge + 0.6))
        path.addCurve(to: CGPoint(x: peak, y: edge - height),
                      control1: CGPoint(x: left + (peak - left) * 0.45, y: edge + 0.2),
                      control2: CGPoint(x: peak - (peak - left) * 0.55, y: edge - height))
        path.addCurve(to: CGPoint(x: right, y: edge + 0.6),
                      control1: CGPoint(x: peak + (right - peak) * 0.55, y: edge - height),
                      control2: CGPoint(x: right - (right - peak) * 0.45, y: edge + 0.2))
        // The underside follows the edge and sags a little over it.
        path.addCurve(to: CGPoint(x: left, y: edge + 0.6),
                      control1: CGPoint(x: right - width * 0.3, y: edge + 2),
                      control2: CGPoint(x: left + width * 0.3, y: edge + 2))
        path.closeSubpath()

        let icicles = piece.variety > 0.35 ? (piece.variety > 0.75 ? 2 : 1) : 0
        for index in 0..<icicles {
            let x = left + width * (index == 0 ? 0.3 + 0.2 * CGFloat(piece.variety) : 0.72)
            let length = 2.2 + 2.3 * CGFloat(SeasonScene.random(Int(piece.x), index))
            path.move(to: CGPoint(x: x - 0.9, y: edge + 1.2))
            path.addQuadCurve(to: CGPoint(x: x, y: edge + 1.2 + length), control: CGPoint(x: x - 0.5, y: edge + 1.2 + length * 0.6))
            path.addQuadCurve(to: CGPoint(x: x + 0.9, y: edge + 1.2), control: CGPoint(x: x + 0.5, y: edge + 1.2 + length * 0.6))
            path.closeSubpath()
        }

        context.saveGState()
        shade(context, strength: 0.8)
        context.addPath(path)
        context.setFillColor(NSColor.white.cgColor)
        context.fillPath()
        context.restoreGState()

        // Bluish where the light doesn't reach, white on top.
        context.addPath(path)
        context.clip()
        let colors = [NSColor.white, NSColor(red: 0.86, green: 0.92, blue: 1, alpha: 1)].map(\.cgColor) as CFArray
        if let gradient = CGGradient(colorsSpace: nil, colors: colors, locations: [0.35, 1]) {
            context.drawLinearGradient(gradient, start: CGPoint(x: 0, y: edge - height), end: CGPoint(x: 0, y: edge + 3), options: [.drawsAfterEndLocation])
        }
        context.setFillColor(NSColor.white.withAlphaComponent(0.9).cgColor)
        for index in 0..<3 {
            let x = left + width * CGFloat(SeasonScene.random(Int(piece.x), 10 + index))
            context.fillEllipse(in: CGRect(x: x - 0.45, y: edge - height * 0.55, width: 0.9, height: 0.9))
        }
    }

    // MARK: Spring

    /// A blossom of five petals on the edge, with a leaf beside some of them.
    private func blossom(_ piece: WindowRim.Piece, edge: CGFloat, in context: CGContext) {
        let size = CGFloat(piece.height), center = CGPoint(x: piece.x, y: edge - size / 2 + 0.6)
        if piece.variety > 0.4 {
            let side: CGFloat = piece.variety > 0.7 ? 1 : -1
            context.saveGState()
            context.translateBy(x: center.x + side * size * 0.55, y: edge - 1.2)
            context.rotate(by: side * -0.5)
            context.addPath(Self.leafPath(length: size * 0.85, width: size * 0.38))
            context.setFillColor(NSColor(srgbRed: 0.42, green: 0.74, blue: 0.4, alpha: 1).cgColor)
            context.fillPath()
            context.restoreGState()
        }
        let petal = piece.variety < 0.5 ? NSColor(srgbRed: 1, green: 0.72, blue: 0.83, alpha: 1)
                                        : NSColor(srgbRed: 1, green: 0.94, blue: 0.96, alpha: 1)
        let path = CGMutablePath(), radius = size * 0.3
        for index in 0..<5 {
            let angle = CGFloat(index) * 2 * .pi / 5 - .pi / 2 + CGFloat(piece.variety)
            let middle = CGPoint(x: center.x + cos(angle) * radius, y: center.y + sin(angle) * radius)
            path.addEllipse(in: CGRect(x: middle.x - radius, y: middle.y - radius, width: 2 * radius, height: 2 * radius))
        }
        context.saveGState()
        shade(context)
        context.addPath(path)
        context.setFillColor(petal.cgColor)
        context.fillPath()
        context.restoreGState()
        // A blush toward the middle, where the petals meet.
        context.setFillColor(NSColor(srgbRed: 0.96, green: 0.5, blue: 0.66, alpha: 0.55).cgColor)
        context.fillEllipse(in: CGRect(x: center.x - size * 0.22, y: center.y - size * 0.22, width: size * 0.44, height: size * 0.44))
        context.setFillColor(NSColor(srgbRed: 1, green: 0.8, blue: 0.3, alpha: 1).cgColor)
        context.fillEllipse(in: CGRect(x: center.x - 1, y: center.y - 1, width: 2, height: 2))
    }

    // MARK: Summer

    /// A drop of dew resting on the edge, clear with a glint of the sun in it.
    private func dew(_ piece: WindowRim.Piece, edge: CGFloat, in context: CGContext) {
        let width = CGFloat(piece.width), height = CGFloat(piece.height)
        let rect = CGRect(x: CGFloat(piece.x) - width / 2, y: edge - height + 0.5, width: width, height: height)
        context.saveGState()
        shade(context, strength: 0.6)
        context.setFillColor(NSColor.white.withAlphaComponent(isDark ? 0.28 : 0.4).cgColor)
        context.fillEllipse(in: rect)
        context.restoreGState()
        context.saveGState()
        context.addEllipse(in: rect)
        context.clip()
        let colors = [NSColor(srgbRed: 0.55, green: 0.9, blue: 1, alpha: 0.15), NSColor(srgbRed: 0.35, green: 0.8, blue: 0.95, alpha: 0.55)]
            .map(\.cgColor) as CFArray
        if let gradient = CGGradient(colorsSpace: nil, colors: colors, locations: [0, 1]) {
            context.drawLinearGradient(gradient, start: CGPoint(x: 0, y: rect.minY), end: CGPoint(x: 0, y: rect.maxY), options: [])
        }
        context.restoreGState()
        context.setStrokeColor(NSColor.white.withAlphaComponent(0.75).cgColor)
        context.setLineWidth(0.5)
        context.strokeEllipse(in: rect.insetBy(dx: 0.25, dy: 0.25))
        context.setFillColor(NSColor.white.cgColor)
        context.fillEllipse(in: CGRect(x: rect.minX + width * 0.22, y: rect.minY + height * 0.18, width: max(1, width * 0.24), height: max(1, width * 0.24)))
        // Now and then the sun catches one.
        if piece.variety > 0.6 { glint(at: CGPoint(x: rect.maxX + 1.6, y: rect.minY - 0.6), size: 2.6, in: context) }
    }

    private func glint(at point: CGPoint, size: CGFloat, in context: CGContext) {
        let path = CGMutablePath(), thin = size * 0.22
        path.move(to: CGPoint(x: point.x, y: point.y - size))
        path.addLine(to: CGPoint(x: point.x + thin, y: point.y - thin))
        path.addLine(to: CGPoint(x: point.x + size, y: point.y))
        path.addLine(to: CGPoint(x: point.x + thin, y: point.y + thin))
        path.addLine(to: CGPoint(x: point.x, y: point.y + size))
        path.addLine(to: CGPoint(x: point.x - thin, y: point.y + thin))
        path.addLine(to: CGPoint(x: point.x - size, y: point.y))
        path.addLine(to: CGPoint(x: point.x - thin, y: point.y - thin))
        path.closeSubpath()
        context.addPath(path)
        context.setFillColor(NSColor(srgbRed: 1, green: 0.86, blue: 0.5, alpha: 0.95).cgColor)
        context.fillPath()
    }

    // MARK: Fall

    /// A small leaf lying on the edge, a little askew.
    private func leaf(_ piece: WindowRim.Piece, edge: CGFloat, in context: CGContext) {
        let tones: [(CGFloat, CGFloat, CGFloat)] = [(0.9, 0.41, 0.23), (0.95, 0.68, 0.24), (0.78, 0.3, 0.17), (0.86, 0.52, 0.2)]
        let tone = tones[min(tones.count - 1, Int(piece.variety * Double(tones.count)))]
        let length = CGFloat(piece.width), width = CGFloat(piece.height)
        context.translateBy(x: piece.x, y: edge - width / 2 + 0.3)
        context.rotate(by: piece.tilt * 0.35)
        context.translateBy(x: -length / 2, y: 0)
        context.saveGState()
        shade(context)
        context.addPath(Self.leafPath(length: length, width: width))
        context.setFillColor(NSColor(srgbRed: tone.0, green: tone.1, blue: tone.2, alpha: 1).cgColor)
        context.fillPath()
        context.restoreGState()
        context.setStrokeColor(NSColor(srgbRed: tone.0 * 0.6, green: tone.1 * 0.55, blue: tone.2 * 0.5, alpha: 0.85).cgColor)
        context.setLineWidth(0.5)
        context.move(to: CGPoint(x: -1.2, y: 0.3))
        context.addLine(to: CGPoint(x: length * 0.85, y: 0))
        context.strokePath()
    }

    /// A pointed leaf from (0, 0) to (length, 0).
    private static func leafPath(length: CGFloat, width: CGFloat) -> CGPath {
        let path = CGMutablePath()
        path.move(to: .zero)
        path.addQuadCurve(to: CGPoint(x: length, y: 0), control: CGPoint(x: length * 0.45, y: -width))
        path.addQuadCurve(to: .zero, control: CGPoint(x: length * 0.45, y: width))
        path.closeSubpath()
        return path
    }
}
