import AppKit
import UnderlayCore

/// Colors in the display's own color space, each converted only once.
@MainActor
final class SeasonPalette {
    let space: CGColorSpace
    private var colors: [Int: CGColor] = [:]
    private var glows: [Int: CGGradient] = [:]

    init(space: CGColorSpace) { self.space = space }

    func color(_ rgb: Int) -> CGColor {
        if let color = colors[rgb] { return color }
        let standard = CGColor(srgbRed: CGFloat(rgb >> 16 & 255) / 255, green: CGFloat(rgb >> 8 & 255) / 255, blue: CGFloat(rgb & 255) / 255, alpha: 1)
        let color = standard.converted(to: space, intent: .defaultIntent, options: nil) ?? standard
        colors[rgb] = color
        return color
    }

    /// From this color to nothing.
    func glow(_ rgb: Int) -> CGGradient? {
        if let glow = glows[rgb] { return glow }
        let colors = [color(rgb), color(rgb).copy(alpha: 0)!] as CFArray
        glows[rgb] = CGGradient(colorsSpace: space, colors: colors, locations: nil)
        return glows[rgb]
    }
}

/// Where a part of the season is drawn.
enum SeasonScenery {
    /// Along the top: what falls, over the whole width, and what lies on the row of tabs.
    case tabs
    /// Along the bottom edge: what stands and rolls there.
    case floor
    /// On the top edge of something inside a panel: what lies or grows there.
    case ledge

    /// How much bigger than on the tabs.
    var zoom: CGFloat {
        switch self {
        case .tabs: 1
        case .floor: 1.6
        case .ledge: 1.25
        }
    }

    var picturesPerSecond: Double { self == .tabs ? 15 : 12 }
}

/// Draws one picture of a scene. `y` counts from the top.
@MainActor
struct SeasonArtist {
    let context: CGContext
    let palette: SeasonPalette
    let size: CGSize
    let time: Double
    let isDark: Bool
    let isEvening: Bool
    var kind = SeasonScenery.tabs
    /// Things lie or stand from here to the right end; left of it they only fall.
    var standFrom: CGFloat = 0

    /// What things are on: the top edge of the tabs, or the bottom edge of the window.
    private var ground: CGFloat { kind == .tabs ? DecorationView.stripHeight + (PanelMetrics.headerHeight - PanelMetrics.tabHeight) / 2 - 0.5 : size.height - (kind == .floor ? 2 : 0) }
    private var scene: SeasonScene { SeasonScene(width: size.width, height: size.height) }
    private var tabs: Int {
        // The bell and the handle stay free.
        let beside = kind == .tabs ? PanelMetrics.besideIcons - FrontBackdrop.radius : 0
        return max(0, Int((size.width - standFrom - beside) / PanelMetrics.iconWidth))
    }

    /// The middle of every `step`th tab.
    private func places(from first: Int, every step: Int) -> [CGFloat] {
        stride(from: first, to: tabs, by: step).map { standFrom + (CGFloat($0) + 0.5) * PanelMetrics.iconWidth }
    }

    func draw(_ season: Season) {
        if kind == .ledge {
            switch season {
            case .winter:
                cap(color(0xFFFFFF), color(0x7F93A8, isDark ? 0 : 0.7))
                lights()
            case .spring: plants()
            case .summer: grass()
            case .fall: for (index, x) in places(from: 0, every: 2).enumerated() { pile(index, x) }
            }
            return
        }
        switch season {
        case .winter: winter()
        case .spring: spring()
        case .summer: summer()
        case .fall: fall()
        }
    }

    // MARK: Winter

    private func winter() {
        let snow = color(0xFFFFFF), edge = color(0x7F93A8, isDark ? 0 : 0.7)
        if kind == .tabs {
            for flake in scene.falling(count: Int(size.width / PanelMetrics.iconWidth) + 5, duration: 8...14, sway: 5, at: time) {
                let opacity = flake.opacity * fading(flake.x, flake.y)
                circle(flake.x, flake.y, 0.8 + flake.variety * 0.8, snow.copy(alpha: opacity * 0.9)!, edge: edge.copy(alpha: edge.alpha * opacity))
            }
            cap(snow, edge)
            lights()
            return
        }
        for (index, x) in places(from: 0, every: 1).enumerated() where index % 4 != 1 && SeasonScene.random(index, 90) < 0.75 {
            fir(x + (SeasonScene.random(index, 91) - 0.5) * 14, height: 9 + 6 * SeasonScene.random(index, 92), snow)
        }
        drift(snow, edge)
        for x in places(from: 1, every: 4) { snowman(x, snow, edge) }
        if let ball = scene.roll(radius: 1.5...5, at: time) {
            rolling(ball) { radius in
                circle(0, 0, radius, snow, edge: edge)
                // Without a mark nobody would see it turn.
                arc(0, 0, radius * 0.55, from: 0.4, to: 2, color(0x9FB4C8), 0.7)
            }
        }
    }

    /// A tree with snow on its branches.
    private func fir(_ x: CGFloat, height: CGFloat, _ snow: CGColor) {
        let green = color(isDark ? 0x3F7D58 : 0x2F6B48)
        fill(CGRect(x: x - 0.7, y: ground - 2, width: 1.4, height: 2), color(0x6B4A32))
        for row in 0..<3 {
            let top = ground - height + CGFloat(row) * height * 0.24, half = height * (0.17 + 0.07 * CGFloat(row)), tall = height * 0.38
            polygon([(x, top), (x + half, top + tall), (x - half, top + tall)], green)
            polygon([(x, top), (x + half * 0.45, top + tall * 0.45), (x + half * 0.1, top + tall * 0.32), (x - half * 0.45, top + tall * 0.45)], snow)
        }
    }

    /// Snow on the ground.
    private func drift(_ snow: CGColor, _ edge: CGColor) {
        let path = CGMutablePath()
        path.move(to: CGPoint(x: 0, y: size.height))
        for x in stride(from: 0, through: size.width + 3, by: 3) {
            path.addLine(to: CGPoint(x: x, y: ground - 0.9 + 0.9 * sin(x / 17) + 0.5 * sin(x / 6.3 + 1)))
        }
        path.addLine(to: CGPoint(x: size.width, y: size.height))
        path.closeSubpath()
        fill(path, snow.copy(alpha: 0.95)!)
        if edge.alpha > 0 { stroke(path, edge, 0.3) }
    }

    /// Where the tabs begin and end, without their round corners.
    private var row: ClosedRange<CGFloat> {
        let start = standFrom + 3
        return start...max(start, standFrom + CGFloat(tabs) * PanelMetrics.iconWidth - 3)
    }

    /// The snow that lies on the row of tabs: how high it is here.
    private func snowHeight(_ x: CGFloat) -> CGFloat {
        let end = min(x - row.lowerBound, row.upperBound - x)
        return (2.6 + 0.8 * sin(x / 13) + 0.5 * sin(x / 5.1 + 1)) * min(max(end / 8, 0), 1).squareRoot()
    }

    private func cap(_ snow: CGColor, _ edge: CGColor) {
        let path = CGMutablePath()
        path.move(to: CGPoint(x: row.lowerBound, y: ground))
        for x in stride(from: row.lowerBound, through: row.upperBound, by: 1.5) { path.addLine(to: CGPoint(x: x, y: ground - snowHeight(x))) }
        path.addLine(to: CGPoint(x: row.upperBound, y: ground))
        path.closeSubpath()
        fill(path, snow.copy(alpha: 0.95)!)
        if edge.alpha > 0 { stroke(path, edge, 0.4) }
    }

    /// A string of lights that lies on that snow.
    private func lights() {
        func height(_ x: CGFloat) -> CGFloat { ground - snowHeight(x) - 0.6 - 0.7 * (1 + sin(x / 4.4)) }
        let ends = (row.lowerBound + 5)...max(row.lowerBound + 5, row.upperBound - 5)
        let wire = CGMutablePath()
        wire.move(to: CGPoint(x: ends.lowerBound, y: height(ends.lowerBound)))
        for x in stride(from: ends.lowerBound + 1.5, through: ends.upperBound, by: 1.5) { wire.addLine(to: CGPoint(x: x, y: height(x))) }
        stroke(wire, color(isDark ? 0x4F8A62 : 0x2F5D3A, 0.95), 0.8)
        let colors = [0xFF5A4F, 0xFFC93C, 0x46C46B, 0x4EA5FF]
        for (index, x) in stride(from: ends.lowerBound + 4, through: ends.upperBound - 2, by: 14).enumerated() {
            let light = 0.5 + 0.5 * sin(time * 2 * .pi / (3 + 2 * SeasonScene.random(index, 40)) + SeasonScene.random(index, 41) * 6)
            let y = height(x) - 1.9, bulb = colors[index % colors.count]
            glow(x, y, 5.5, bulb, 0.65 * light)
            ellipse(x, y, 1.5, 2, color(bulb, 0.6 + 0.4 * light))
        }
    }

    private func snowman(_ x: CGFloat, _ snow: CGColor, _ edge: CGColor) {
        // A black hat can't be seen on a dark background.
        let dark = color(0x2B2F36), hat = color(isDark ? 0x8A5A3C : 0x2B2F36)
        circle(x, ground - 3.4, 3.6, snow, edge: edge)
        circle(x, ground - 8.2, 2.5, snow, edge: edge)
        // Scarf, hat, eyes, nose.
        fill(CGRect(x: x - 2, y: ground - 7.2, width: 4, height: 1.1), color(0xD6453D))
        fill(CGRect(x: x + 0.9, y: ground - 7, width: 1.1, height: 2.6), color(0xD6453D))
        fill(CGRect(x: x - 2.6, y: ground - 10.8, width: 5.2, height: 0.8), hat)
        fill(CGRect(x: x - 1.6, y: ground - 13, width: 3.2, height: 2.4), hat)
        circle(x - 0.8, ground - 8.8, 0.35, dark)
        circle(x + 0.9, ground - 8.8, 0.35, dark)
        polygon([(x + 0.1, ground - 8.4), (x + 2.2, ground - 7.9), (x + 0.1, ground - 7.6)], color(0xF28C28))
        circle(x, ground - 4.6, 0.35, dark)
        circle(x, ground - 3, 0.35, dark)
    }

    // MARK: Spring

    private func spring() {
        let water = color(isDark ? 0x8CC8F5 : 0x3E8FCB)
        guard kind == .tabs else {
            plants()
            return
        }
        for x in places(from: 2, every: 4) { ellipse(x, ground - 0.4, 9, 1.3, water.copy(alpha: 0.45)!) }
        let width = Int(size.width / PanelMetrics.iconWidth)
        for drop in scene.rain(count: width + 2, ground: ground, at: time) {
            switch drop {
            case .falling(let x, let y): line(x, max(y - 3, 0), x, y, water.copy(alpha: 0.75)!, 0.8)
            case .ring(let x, let progress):
                guard x > standFrom else { continue }
                context.setStrokeColor(water.copy(alpha: 0.8 * (1 - progress))!)
                context.setLineWidth(0.6)
                context.strokeEllipse(in: CGRect(x: x - 1 - 3.5 * progress, y: ground - 0.8 - 0.8 * progress, width: 2 + 7 * progress, height: 0.8 + 1.6 * progress))
            }
        }
    }

    private func plants() {
        for index in 0..<tabs * 2 { plant(index, x: standFrom + (CGFloat(index) + 0.25 + 0.5 * SeasonScene.random(index, 50)) * PanelMetrics.iconWidth / 2) }
    }

    private func plant(_ index: Int, x: CGFloat) {
        let grown = SeasonScene.growth(index, at: time)
        guard grown > 0 else { return }
        let green = color(isDark ? 0x6CCB72 : 0x3C9A47), kind = SeasonScene.random(index, 51)
        let height = (4 + 6 * SeasonScene.random(index, 52)) * grown
        let lean = sin(time * 0.6 + Double(index)) * 0.6 * grown
        let top = CGPoint(x: x + lean, y: ground - height)
        line(x, ground, top.x, top.y, green, 0.9)
        for side in [-1.0, 1] {
            leaf(x + side * 1.5 * grown, ground - height * 0.45, length: 3 * grown, angle: side * -0.6, green)
        }
        guard kind < 0.6, grown > 0.6 else { return }
        let open = (grown - 0.6) / 0.4
        let petals = color([0xFF8FB8, 0xFFD84D, 0xC79BFF, 0xFF7A6B][Int(kind / 0.15) % 4])
        for petal in 0..<5 {
            let angle = Double(petal) * 2 * .pi / 5
            circle(top.x + cos(angle) * 1.4 * open, top.y + sin(angle) * 1.4 * open, 1.1 * open, petals)
        }
        circle(top.x, top.y, 0.8 * open, color(0xFFF3B0))
    }

    // MARK: Summer

    private func summer() {
        guard kind == .floor else { return isEvening ? fireflies() : sun() }
        if let ball = scene.roll(radius: 5...5, at: time) {
            rolling(ball) { radius in
                circle(0, 0, radius, color(0xFFFFFF), edge: color(0x7F93A8, 0.6))
                for (index, stripe) in [0xF2564B, 0x3C9DF0, 0xFFC93C].enumerated() {
                    let start = Double(index) * 2 * .pi / 3
                    let path = CGMutablePath()
                    path.move(to: .zero)
                    path.addArc(center: .zero, radius: radius - 0.4, startAngle: start, endAngle: start + .pi / 3, clockwise: false)
                    path.closeSubpath()
                    fill(path, color(stripe))
                }
                circle(0, 0, 0.9, color(0xFFFFFF))
            }
        }
        // In front, so that the ball rolls through it.
        grass()
    }

    private func grass() {
        for index in 0..<Int((size.width - standFrom) / 3) {
            let x = standFrom + (CGFloat(index) + 0.5) * 3, height = 2.5 + 3 * SeasonScene.random(index, 60)
            let lean = sin(time * 0.8 + x / 18) * 0.9 + (SeasonScene.random(index, 61) - 0.5) * 2
            let shades = isDark ? [0x5FBF63, 0x4AA853, 0x7BD177] : [0x3E9B47, 0x2F8A3C, 0x58B25C]
            line(x, ground, x + lean, ground - height, color(shades[index % 3]), 1)
        }
    }

    private func sun() {
        let x = size.width - 14, y: CGFloat = 9
        glow(x, y, 9, 0xFFD84D, 0.7)
        for ray in 0..<8 {
            let angle = Double(ray) * .pi / 4 + time * 0.1, length = 6.6 + 0.5 * sin(time * 0.9 + Double(ray))
            line(x + cos(angle) * 5, y + sin(angle) * 5, x + cos(angle) * length, y + sin(angle) * length, color(0xF8B62D), 1)
        }
        circle(x, y, 3.9, color(0xFFC62E))
    }

    private func fireflies() {
        for index in 0..<Int(size.width / PanelMetrics.iconWidth) {
            let pace = 0.15 + 0.12 * SeasonScene.random(index, 70), phase = SeasonScene.random(index, 71) * 6
            let x = (CGFloat(index) + 0.5) * PanelMetrics.iconWidth + sin(time * pace + phase) * 10
            let y = 9 + sin(time * pace * 1.7 + phase * 2) * 6
            let light = pow(0.5 + 0.5 * sin(time * 1.2 + phase * 3), 2)
            glow(x, y, 6, 0xE9F56A, 0.75 * light)
            circle(x, y, 1.2, color(isDark ? 0xF4FF9A : 0xB8B400, 0.25 + 0.75 * light))
        }
    }

    // MARK: Fall

    private static let leafColors = [0xE0662B, 0xC9402F, 0xEBA72F, 0xA5672F]

    private func fall() {
        for (index, x) in places(from: 0, every: 3).enumerated() { pile(index, x) }
        guard kind == .floor else {
            for piece in scene.falling(count: Int(size.width / PanelMetrics.iconWidth) + 2, duration: 7...12, sway: 7, at: time) {
                let shade = Self.leafColors[Int(piece.variety * 4) % 4]
                leaf(piece.x, piece.y, length: 4.5, angle: piece.angle, color(shade, piece.opacity * fading(piece.x, piece.y)))
            }
            return
        }
        for x in places(from: 1, every: 4) { pumpkin(x + PanelMetrics.iconWidth / 2) }
        if let acorn = scene.roll(radius: 3...3, at: time) {
            rolling(acorn) { radius in
                ellipse(0, 0.6, radius * 0.8, radius, color(0xB9793A))
                ellipse(0, -radius * 0.55, radius * 0.95, radius * 0.5, color(0x6E4A2A))
                line(0, -radius, 0, -radius - 1.2, color(0x6E4A2A), 0.8)
            }
        }
    }

    private func pile(_ index: Int, _ x: CGFloat) {
        let grown = SeasonScene.pile(index, at: time), leaves = 14
        for leafIndex in 0..<leaves {
            // One after another, the lowest first.
            let share = min(max(grown * Double(leaves) - Double(leafIndex), 0), 1)
            guard share > 0 else { break }
            let row = leafIndex < 7 ? 0 : leafIndex < 12 ? 1 : 2, inRow = [7, 5, 2][row], column = leafIndex - [0, 7, 12][row]
            let offset = (Double(column) + 0.5 - Double(inRow) / 2) * 2.4
            leaf(x + offset, ground - 1 - CGFloat(row) * 1.5, length: 4.2, angle: (SeasonScene.random(index, leafIndex, 80) - 0.5) * 2,
                 color(Self.leafColors[(leafIndex * 3 + index) % 4], share))
        }
    }

    private func pumpkin(_ x: CGFloat) {
        guard x < size.width - 4 else { return }
        let y = ground - 4
        if isEvening {
            let flicker = 0.85 + 0.15 * sin(time * 2.3 + x) * sin(time * 1.1)
            glow(x, y, 12, 0xFFB02E, 0.6 * flicker)
        }
        for (offset, shade) in [(-2.6, 0xDD6F1C), (2.6, 0xDD6F1C), (0, 0xF28A2B)] { ellipse(x + offset, y, 2.9, 4, color(shade)) }
        line(x, y - 3.8, x + 0.8, y - 5.8, color(isDark ? 0x7FA25A : 0x56763A), 1.2)
        let face = isEvening ? color(0xFFE26A) : color(0x7A3B10, 0.85)
        polygon([(x - 2.9, y - 0.6), (x - 1.9, y - 2.2), (x - 0.9, y - 0.6)], face)
        polygon([(x + 0.9, y - 0.6), (x + 1.9, y - 2.2), (x + 2.9, y - 0.6)], face)
        polygon([(x - 3, y + 0.7), (x - 1, y + 1.2), (x, y + 0.8), (x + 1, y + 1.2), (x + 3, y + 0.7), (x + 1.4, y + 2.4), (x - 1.4, y + 2.4)], face)
    }

    // MARK: Shapes

    /// Draws around (0, 0) what rolls on the ground. It fades in and out at the ends of the strip.
    private func rolling(_ roll: SeasonScene.Roll, _ shape: (CGFloat) -> Void) {
        context.saveGState()
        context.setAlpha(min(max(min(roll.x, size.width - roll.x) / 10, 0), 1))
        context.translateBy(x: roll.x, y: ground - roll.radius)
        context.rotate(by: roll.angle)
        context.beginTransparencyLayer(auxiliaryInfo: nil)
        shape(roll.radius)
        context.endTransparencyLayer()
        context.restoreGState()
    }

    private func color(_ rgb: Int, _ alpha: Double = 1) -> CGColor {
        alpha == 1 ? palette.color(rgb) : palette.color(rgb).copy(alpha: alpha)!
    }

    private func circle(_ x: CGFloat, _ y: CGFloat, _ radius: CGFloat, _ color: CGColor, edge: CGColor? = nil) {
        ellipse(x, y, radius, radius, color)
        guard let edge, edge.alpha > 0 else { return }
        context.setStrokeColor(edge)
        context.setLineWidth(0.5)
        context.strokeEllipse(in: CGRect(x: x - radius, y: y - radius, width: radius * 2, height: radius * 2))
    }

    /// Light that gets weaker toward the edge.
    private func glow(_ x: CGFloat, _ y: CGFloat, _ radius: CGFloat, _ rgb: Int, _ alpha: Double) {
        guard let gradient = palette.glow(rgb) else { return }
        let center = CGPoint(x: x, y: y)
        context.setAlpha(alpha)
        context.drawRadialGradient(gradient, startCenter: center, startRadius: 0, endCenter: center, endRadius: radius, options: [])
        context.setAlpha(1)
    }

    /// Pieces get fainter behind the tabs, so that the icons stay easy to read, and never reach the title and buttons
    /// left of them, which are behind this view.
    private func fading(_ x: CGFloat, _ y: CGFloat) -> Double {
        x < standFrom ? min(max((ground - y) / 5, 0), 1) : 1 - 0.55 * min(max((y - ground) / 6, 0), 1)
    }

    private func ellipse(_ x: CGFloat, _ y: CGFloat, _ halfWidth: CGFloat, _ halfHeight: CGFloat, _ color: CGColor) {
        context.setFillColor(color)
        context.fillEllipse(in: CGRect(x: x - halfWidth, y: y - halfHeight, width: halfWidth * 2, height: halfHeight * 2))
    }

    private func fill(_ rect: CGRect, _ color: CGColor) {
        context.setFillColor(color)
        context.fill(rect)
    }

    private func fill(_ path: CGPath, _ color: CGColor) {
        context.setFillColor(color)
        context.addPath(path)
        context.fillPath()
    }

    private func polygon(_ points: [(CGFloat, CGFloat)], _ color: CGColor) {
        let path = CGMutablePath()
        path.addLines(between: points.map { CGPoint(x: $0.0, y: $0.1) })
        path.closeSubpath()
        fill(path, color)
    }

    private func stroke(_ path: CGPath, _ color: CGColor, _ width: CGFloat) {
        context.setStrokeColor(color)
        context.setLineWidth(width)
        context.setLineCap(.round)
        context.addPath(path)
        context.strokePath()
    }

    private func line(_ x1: CGFloat, _ y1: CGFloat, _ x2: CGFloat, _ y2: CGFloat, _ color: CGColor, _ width: CGFloat) {
        let path = CGMutablePath()
        path.move(to: CGPoint(x: x1, y: y1))
        path.addLine(to: CGPoint(x: x2, y: y2))
        stroke(path, color, width)
    }

    private func arc(_ x: CGFloat, _ y: CGFloat, _ radius: CGFloat, from start: Double, to end: Double, _ color: CGColor, _ width: CGFloat) {
        let path = CGMutablePath()
        path.addArc(center: CGPoint(x: x, y: y), radius: radius, startAngle: start, endAngle: end, clockwise: false)
        stroke(path, color, width)
    }

    /// A pointed leaf around its middle.
    private func leaf(_ x: CGFloat, _ y: CGFloat, length: CGFloat, angle: Double, _ color: CGColor) {
        let half = length / 2, bulge = length * 0.42
        let path = CGMutablePath()
        path.move(to: CGPoint(x: -half, y: 0))
        path.addQuadCurve(to: CGPoint(x: half, y: 0), control: CGPoint(x: 0, y: -bulge))
        path.addQuadCurve(to: CGPoint(x: -half, y: 0), control: CGPoint(x: 0, y: bulge))
        context.saveGState()
        context.translateBy(x: x, y: y)
        context.rotate(by: angle)
        fill(path, color)
        context.restoreGState()
    }
}
