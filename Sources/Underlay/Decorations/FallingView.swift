import AppKit
import UnderlayCore

/// Snow, petals, seeds or leaves that drift down the whole view. Each piece follows its own path again and again; macOS
/// moves them by itself, so this costs the app no work for each picture. It takes no clicks.
@MainActor
final class FallingView: NSView {
    /// Set while it should be seen.
    var season: Season? { didSet { if season != oldValue { rebuild() } } }
    /// Pieces for a million square points, about a laptop's screen.
    private let density: Double
    private var builtSize = CGSize.zero

    init(density: Double) {
        self.density = density
        super.init(frame: .zero)
        wantsLayer = true
        layer?.masksToBounds = true
        isHidden = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func layout() {
        super.layout()
        if builtSize != bounds.size { rebuild() }
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        rebuild()
    }

    private func rebuild() {
        isHidden = season == nil
        builtSize = bounds.size
        layer?.sublayers = nil
        guard let season, let layer, bounds.width > 0, bounds.height > 0 else { return }
        let isDark = effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
        let pictures = Self.pieces(season, isDark: isDark)
        guard !pictures.isEmpty else { return }
        for index in 0..<Int(density * bounds.width * bounds.height / 1_000_000) {
            layer.addSublayer(piece(index, pictures[index % pictures.count], season))
        }
    }

    private func piece(_ index: Int, _ picture: CGImage, _ season: Season) -> CALayer {
        func chance(_ seed: Int) -> Double { SeasonScene.random(index, seed) }
        let piece = CALayer(), scale = (season == .winter ? 0.35 : 0.65) + 0.65 * chance(100), margin = 12.0
        piece.contents = picture
        piece.bounds = CGRect(x: 0, y: 0, width: Double(picture.width) / Self.scale * scale, height: Double(picture.height) / Self.scale * scale)
        piece.opacity = Float(0.6 + 0.4 * chance(101))
        // Bigger ones seem nearer, so they fall faster.
        let seconds = (bounds.height + 2 * margin) / ((season == .summer ? 16 : 26) + 22 * scale)
        let x = chance(102) * bounds.width, sway = 10 + 26 * chance(103), turns = 2 + Double(Int(3 * chance(104))), phase = chance(105) * 2 * .pi
        let path = CGMutablePath(), steps = 48
        for step in 0...steps {
            let part = Double(step) / Double(steps)
            let point = CGPoint(x: x + sway * sin(phase + part * turns * 2 * .pi), y: bounds.height + margin - part * (bounds.height + 2 * margin))
            if step == 0 { path.move(to: point) } else { path.addLine(to: point) }
        }
        let fall = CAKeyframeAnimation(keyPath: "position")
        fall.path = path
        fall.calculationMode = .paced
        let spin = CABasicAnimation(keyPath: "transform.rotation.z")
        spin.fromValue = phase
        spin.toValue = phase + (season == .winter ? 0 : (chance(106) < 0.5 ? -1 : 1) * 2 * .pi * (1 + Double(Int(3 * chance(107)))))
        let both = CAAnimationGroup()
        both.animations = [fall, spin]
        both.duration = seconds
        both.repeatCount = .infinity
        // From the start they are everywhere on their way.
        both.timeOffset = chance(108) * seconds
        both.isRemovedOnCompletion = false
        piece.position = CGPoint(x: x, y: -100)
        piece.add(both, forKey: "fall")
        return piece
    }

    // MARK: The pieces

    private static let scale: CGFloat = 2

    private static func pieces(_ season: Season, isDark: Bool) -> [CGImage] {
        switch season {
        case .winter: [flake(isDark: isDark)].compactMap(\.self)
        case .spring: [0xFFB7D0, 0xFF9DBF, 0xFFE0EA].compactMap { leaf($0, length: 9, bulge: 0.7) }
        case .summer: [0xFFF3B0, 0xFFFFFF].compactMap { leaf($0, length: 5, bulge: 0.8) }
        case .fall: [0xE0662B, 0xC9402F, 0xEBA72F, 0xA5672F].compactMap { leaf($0, length: 13, bulge: 0.42) }
        }
    }

    private static func picture(_ side: CGFloat, _ draw: (CGContext) -> Void) -> CGImage? {
        let pixels = Int(side * scale)
        guard let context = CGContext(data: nil, width: pixels, height: pixels, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return nil }
        context.scaleBy(x: scale, y: scale)
        context.translateBy(x: side / 2, y: side / 2)
        draw(context)
        return context.makeImage()
    }

    private static func flake(isDark: Bool) -> CGImage? {
        picture(12) { context in
            // On a light background white alone can't be seen.
            if !isDark { context.setShadow(offset: .zero, blur: 3, color: CGColor(srgbRed: 0.35, green: 0.45, blue: 0.6, alpha: 0.9)) }
            context.setFillColor(CGColor(gray: 1, alpha: 0.95))
            context.fillEllipse(in: CGRect(x: -3, y: -3, width: 6, height: 6))
        }
    }

    private static func leaf(_ rgb: Int, length: CGFloat, bulge: CGFloat) -> CGImage? {
        picture(length + 2) { context in
            let half = length / 2, side = length * bulge
            context.move(to: CGPoint(x: -half, y: 0))
            context.addQuadCurve(to: CGPoint(x: half, y: 0), control: CGPoint(x: 0, y: -side))
            context.addQuadCurve(to: CGPoint(x: -half, y: 0), control: CGPoint(x: 0, y: side))
            context.setFillColor(SeasonPalette(space: CGColorSpace(name: CGColorSpace.sRGB)!).color(rgb).copy(alpha: 0.9)!)
            context.fillPath()
        }
    }
}
