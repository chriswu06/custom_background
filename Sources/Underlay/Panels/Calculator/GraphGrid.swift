import AppKit
import UnderlayCore

/// The graph's grid, axes and numbers.
struct GraphGrid {
    let viewport: GraphViewport
    let size: CGSize

    private var xs: GridScale { GridScale(unitsPerPoint: viewport.unitsPerPointX) }
    private var ys: GridScale { GridScale(unitsPerPoint: viewport.unitsPerPointY) }

    private static let margin: CGFloat = 4

    func draw(in context: CGContext) {
        let (xRange, yRange) = (viewport.xRange(in: size), viewport.yRange(in: size))
        lines(xs.allLines(in: xRange), ys.allLines(in: yRange), NSColor.labelColor.withAlphaComponent(0.06), in: context)
        lines(xs.lines(in: xRange), ys.lines(in: yRange), NSColor.labelColor.withAlphaComponent(0.13), in: context)
        lines([0], [0], NSColor.labelColor.withAlphaComponent(0.55), in: context)

        // Beside the axes, or at the edge nearest to an axis that is out of view.
        let origin = viewport.position(of: GraphPoint(x: 0, y: 0), in: size)
        var last = -CGFloat.infinity
        for x in xs.lines(in: xRange) where x != 0 {
            let text = label(xs.label(x), isOnAxis: (0...size.height).contains(origin.y))
            let box = text.size()
            let left = viewport.position(of: GraphPoint(x: x, y: 0), in: size).x - box.width / 2
            // Long numbers would run into each other.
            guard left > last + 6, left >= 0, left + box.width <= size.width else { continue }
            last = left + box.width
            text.draw(at: CGPoint(x: left, y: min(max(origin.y + 3, Self.margin), size.height - box.height - Self.margin)))
        }
        for y in ys.lines(in: yRange) where y != 0 {
            let text = label(ys.label(y), isOnAxis: (0...size.width).contains(origin.x))
            let box = text.size()
            let top = viewport.position(of: GraphPoint(x: 0, y: y), in: size).y - box.height / 2
            guard top >= 0, top + box.height <= size.height else { continue }
            text.draw(at: CGPoint(x: min(max(origin.x - box.width - 5, Self.margin), size.width - box.width - Self.margin), y: top))
        }
        if (0...size.width).contains(origin.x), (0...size.height).contains(origin.y) {
            let zero = label("0", isOnAxis: true)
            zero.draw(at: CGPoint(x: origin.x - zero.size().width - 5, y: origin.y + 3))
        }
    }

    private func label(_ text: String, isOnAxis: Bool) -> NSAttributedString {
        NSAttributedString(string: text, attributes: [
            .font: NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .regular),
            .foregroundColor: isOnAxis ? NSColor.labelColor.withAlphaComponent(0.75) : .secondaryLabelColor,
        ])
    }

    private func lines(_ xs: [Double], _ ys: [Double], _ color: NSColor, in context: CGContext) {
        color.setFill()
        for x in xs {
            let place = viewport.position(of: GraphPoint(x: x, y: 0), in: size).x
            if (0...size.width).contains(place) { context.fill(CGRect(x: place.rounded() - 0.5, y: 0, width: 1, height: size.height)) }
        }
        for y in ys {
            let place = viewport.position(of: GraphPoint(x: 0, y: y), in: size).y
            if (0...size.height).contains(place) { context.fill(CGRect(x: 0, y: place.rounded() - 0.5, width: size.width, height: 1)) }
        }
    }
}
