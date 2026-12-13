import CoreGraphics
import Foundation

/// Turns a curve into lines on screen: one for each piece without a gap or jump.
public struct CurveSampler {
    private let viewport: GraphViewport
    private let size: CGSize

    public init(viewport: GraphViewport, size: CGSize) {
        self.viewport = viewport
        self.size = size
    }

    /// Positions from the top left of the graph, from left to right. Far outside the view their height is cut off.
    public func segments(of program: MathProgram) -> [[CGPoint]] {
        guard size.width >= 1, size.height >= 1, size.width < 100_000 else { return [] }
        var tracer = Tracer(program: program, viewport: viewport, size: size)
        tracer.run()
        return tracer.segments
    }
}

private struct Sample {
    var x: Double
    /// From the top of the graph, in points. Not finite where the curve is undefined.
    var height: Double
    var isDefined: Bool { height.isFinite }
}

private struct Tracer {
    let program: MathProgram
    let viewport: GraphViewport
    let size: CGSize
    var segments: [[CGPoint]] = []

    private var current: [CGPoint] = []
    /// Curves with more detail than pixels would be refined without end.
    private var budget = 40_000
    private var limits: ClosedRange<Double>

    /// How far the drawn line may be from the curve, in points.
    private static let tolerance = 0.2
    private static let maximumDepth = 7
    /// A step higher than this is checked for being a jump.
    private static let visibleStep = 1.0

    init(program: MathProgram, viewport: GraphViewport, size: CGSize) {
        self.program = program
        self.viewport = viewport
        self.size = size
        limits = -size.height...(2 * size.height)
    }

    /// One sample for each point of width, at multiples of that width, then more where they are needed.
    mutating func run() {
        let width = viewport.unitsPerPointX
        let range = viewport.xRange(in: size)
        let first = (range.lowerBound / width).rounded(.down) - 1
        let count = Int((range.upperBound / width).rounded(.up) - first) + 1
        var previous = sample(first * width)
        start(at: previous)
        for step in 1...max(count, 1) {
            let next = sample((first + Double(step)) * width)
            connect(previous, next, depth: 0)
            previous = next
        }
        finish()
    }

    private mutating func sample(_ x: Double) -> Sample {
        budget -= 1
        return Sample(x: x, height: size.height / 2 - (program.value(at: x) - viewport.center.y) / viewport.unitsPerPointY)
    }

    // MARK: Pieces

    private mutating func start(at sample: Sample) {
        finish()
        if sample.isDefined { append(sample) }
    }

    private mutating func finish() {
        // Single points, such as those of x^x at -1 and -2, depend on where the samples fall.
        if let first = current.first, let last = current.last, last.x - first.x > 0.001 { segments.append(current) }
        current = []
    }

    private mutating func append(_ sample: Sample) {
        let x = size.width / 2 + (sample.x - viewport.center.x) / viewport.unitsPerPointX
        current.append(CGPoint(x: x, y: min(max(sample.height, limits.lowerBound), limits.upperBound)))
    }

    // MARK: From one sample to the next. The first one is drawn already.

    private mutating func connect(_ a: Sample, _ b: Sample, depth: Int) {
        switch (a.isDefined, b.isDefined) {
        case (false, false): return
        case (true, false):
            let edge = edge(from: a, toward: b)
            join(a, edge, depth: depth)
            finish()
        case (false, true):
            let edge = edge(from: b, toward: a)
            start(at: edge)
            join(edge, b, depth: depth)
        case (true, true):
            join(a, b, depth: depth)
        }
    }

    /// The last place where the curve is defined.
    private mutating func edge(from inside: Sample, toward outside: Sample) -> Sample {
        var (inside, outside) = (inside, outside.x)
        for _ in 0..<60 {
            let x = (inside.x + outside) / 2
            guard x != inside.x, x != outside else { break }
            let middle = sample(x)
            if middle.isDefined { inside = middle } else { outside = x }
        }
        return inside
    }

    /// Both ends are defined.
    private mutating func join(_ a: Sample, _ b: Sample, depth: Int) {
        let x = (a.x + b.x) / 2
        guard x > a.x, x < b.x else { return append(b) }
        let middle = sample(x)
        guard middle.isDefined else {
            connect(a, middle, depth: depth + 1)
            connect(middle, b, depth: depth + 1)
            return
        }
        if isOutside(a, middle, b) { return append(b) }
        let isStraight = abs(middle.height - (a.height + b.height) / 2) <= Self.tolerance
        if !isStraight, depth < Self.maximumDepth, budget > 0 {
            join(a, middle, depth: depth + 1)
            join(middle, b, depth: depth + 1)
        } else {
            step(a, middle)
            step(middle, b)
        }
    }

    private func isOutside(_ samples: Sample...) -> Bool {
        samples.allSatisfy { $0.height < 0 } || samples.allSatisfy { $0.height > size.height }
    }

    /// A short step that will not be refined any more: either a line or a jump. Halving it again and again
    /// makes the step of a steep curve small, but not that of a jump, and that of a pole grows.
    private mutating func step(_ a: Sample, _ b: Sample) {
        guard abs(a.height - b.height) > Self.visibleStep else { return append(b) }
        var (left, right) = (a, b)
        var before: [Sample] = [], after: [Sample] = []
        for _ in 0..<60 {
            let x = (left.x + right.x) / 2
            guard x > left.x, x < right.x else { break }
            let middle = sample(x)
            guard middle.isDefined else {
                let (end, beginning) = (edge(from: left, toward: middle), edge(from: right, toward: middle))
                return breakCurve(before + [end], [beginning] + after.reversed(), b)
            }
            if abs(middle.height - left.height) > abs(right.height - middle.height) {
                right = middle
                after.append(middle)
            } else {
                left = middle
                before.append(middle)
            }
            if abs(left.height - right.height) <= Self.visibleStep { return append(b) }
        }
        breakCurve(before, after.reversed(), b)
    }

    private mutating func breakCurve(_ before: [Sample], _ after: [Sample], _ b: Sample) {
        before.forEach { append($0) }
        if let first = after.first {
            start(at: first)
            after.dropFirst().forEach { append($0) }
            append(b)
        } else {
            start(at: b)
        }
    }
}
