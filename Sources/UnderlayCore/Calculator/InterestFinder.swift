import Foundation

/// A place on the graph worth a dot.
public struct InterestPoint: Equatable, Sendable {
    public enum Kind: CaseIterable, Sendable {
        case root, yIntercept, minimum, maximum, intersection
    }

    public var point: GraphPoint
    /// What it is, for each in the order above. The lowest point of `x^2` is a root and the y-intercept too.
    public var kinds: [Kind]
    /// Indices of the curves it lies on.
    public var curves: [Int]
}

/// Finds points of interest by sampling each curve and narrowing down what happens between two samples.
/// What is smaller than the distance of the samples can be missed.
public struct InterestFinder: Sendable {
    private let xRange: ClosedRange<Double>
    private let yRange: ClosedRange<Double>
    private let xSpan: Double
    /// The distance of two samples.
    private let width: Double
    private let xs: [Double]

    private static let sampleCount = 1500
    /// More of one kind on one curve would be closer together than anyone can click.
    private static let maximumCount = 60

    public init(xRange: ClosedRange<Double>, yRange: ClosedRange<Double>) {
        self.xRange = xRange
        self.yRange = yRange
        xSpan = xRange.upperBound - xRange.lowerBound
        width = xSpan / Double(Self.sampleCount)
        guard width > 0, width.isFinite else {
            xs = []
            return
        }
        // Multiples of the distance, so that 0 is always one of them.
        let first = (xRange.lowerBound / width).rounded(.down)
        let last = (xRange.upperBound / width).rounded(.up)
        xs = (0...Int(last - first)).map { [width] in (first + Double($0)) * width }
    }

    /// Nil if it was stopped.
    public func points(of curves: [MathProgram], isCancelled: () -> Bool = { false }) -> [InterestPoint]? {
        guard !xs.isEmpty else { return [] }
        var found: [InterestPoint] = []
        var samples: [[Double]] = []
        for (index, curve) in curves.enumerated() {
            if isCancelled() { return nil }
            let heights = xs.map(curve.value(at:))
            samples.append(heights)
            let line = Line(curve: curve, heights: heights)
            let roots = zeros(of: line.value, heights: heights, noise: nil)
            add(limited(roots).map { GraphPoint(x: $0, y: 0) }, .root, [index], to: &found)
            if xRange.contains(0) { add([GraphPoint(x: 0, y: curve.value(at: 0))], .yIntercept, [index], to: &found) }
            for kind in [InterestPoint.Kind.minimum, .maximum] {
                if isCancelled() { return nil }
                let places = extremes(of: line, isMaximum: kind == .maximum)
                add(limited(places).map { GraphPoint(x: $0, y: curve.value(at: $0)) }, kind, [index], to: &found)
            }
        }
        for first in curves.indices {
            for second in curves.indices.dropFirst(first + 1) where curves[first] !== curves[second] {
                if isCancelled() { return nil }
                let (a, b) = (curves[first], curves[second])
                let heights = zip(samples[first], samples[second]).map { $0 - $1 }
                let places = zeros(of: { a.value(at: $0) - b.value(at: $0) }, heights: heights,
                                   noise: noise(samples[first], samples[second]))
                add(limited(places).map { GraphPoint(x: $0, y: a.value(at: $0)) }, .intersection, [first, second], to: &found)
            }
        }
        return found
    }

    private struct Line {
        let curve: MathProgram
        let heights: [Double]
        func value(_ x: Double) -> Double { curve.value(at: x) }
    }

    // MARK: Collecting

    private func limited(_ places: [Double]) -> [Double] { places.count > Self.maximumCount ? [] : places }

    private func add(_ points: [GraphPoint], _ kind: InterestPoint.Kind, _ curves: [Int], to found: inout [InterestPoint]) {
        let ySpan = yRange.upperBound - yRange.lowerBound
        for point in points where xRange.contains(point.x) && point.y.isFinite && yRange.contains(point.y) {
            if let index = found.firstIndex(where: {
                abs($0.point.x - point.x) <= 1e-6 * xSpan && abs($0.point.y - point.y) <= 1e-6 * ySpan
            }) {
                if !found[index].kinds.contains(kind) { found[index].kinds.append(kind) }
                found[index].curves = Set(found[index].curves + curves).sorted()
            } else {
                found.append(InterestPoint(point: point, kinds: [kind], curves: curves))
            }
        }
    }

    /// How large the difference of two equal curves can be at each sample, only from rounding.
    private func noise(_ a: [Double], _ b: [Double]) -> [Double] {
        let sizes = zip(a, b).map { max(abs($0), abs($1)) }.map { $0.isFinite ? $0 : 0 }
        return sizes.indices.map { index in
            1e-10 * max(sizes[index], sizes[max(index - 1, 0)], sizes[min(index + 1, sizes.count - 1)])
        }
    }

    // MARK: Zeros

    /// Where `value` is 0: where it changes its sign, touches 0, or begins at 0. Not where it stays 0.
    private func zeros(of value: (Double) -> Double, heights: [Double], noise: [Double]?) -> [Double] {
        var places: [Double] = []
        func isZero(_ index: Int) -> Bool { abs(heights[index]) <= (noise?[index] ?? 0) }
        func isDefined(_ index: Int) -> Bool { heights.indices.contains(index) && heights[index].isFinite }

        var index = 0
        while index < heights.count, places.count <= Self.maximumCount {
            defer { index += 1 }
            guard isDefined(index) else { continue }
            if isZero(index) {
                var last = index
                while isDefined(last + 1), isZero(last + 1) { last += 1 }
                let run = index...last
                let (before, after) = (index - 1, last + 1)
                defer { index = last }
                if run.count == 1, heights[index] == 0 {
                    places.append(xs[index])
                    // It can cross a second time before the next sample.
                    for side in [before, after] where isDefined(side) && !isZero(side) {
                        let near = xs[index] + (xs[side] - xs[index]) * 1e-3
                        let height = value(near)
                        if height != 0, (height < 0) != (heights[side] < 0),
                           let place = crossing(of: value, min(near, xs[side]), max(near, xs[side])) { places.append(place) }
                    }
                } else if run.count < heights.count / 4, run.contains(where: { heights[$0] != 0 }), isDefined(before), isDefined(after) {
                    // Smaller than rounding could explain, but not everywhere: they meet here.
                    if (heights[before] < 0) != (heights[after] < 0) {
                        if let place = crossing(of: value, xs[before], xs[after]) { places.append(place) }
                    } else {
                        places += touching(value, xs[before], xs[after], sign: heights[before] < 0 ? -1 : 1,
                                           dust: 1e-5 * (noise?[index] ?? 0))
                    }
                }
                continue
            }
            if !isDefined(index - 1), index > 0 { places += zeroAtEdge(value, inside: index, outside: index - 1, heights) }
            if !isDefined(index + 1) {
                if index + 1 < heights.count { places += zeroAtEdge(value, inside: index, outside: index + 1, heights) }
                continue
            }
            let height = heights[index], next = heights[index + 1]
            if !isZero(index + 1), (height < 0) != (next < 0) {
                if let place = crossing(of: value, xs[index], xs[index + 1]) { places.append(place) }
            } else if isDefined(index - 1), !isZero(index - 1), !isZero(index + 1), (heights[index - 1] < 0) == (height < 0),
                      abs(height) < abs(heights[index - 1]), abs(height) <= abs(next) {
                // With two equal heights the lowest place is between them.
                let end = height == next && index + 2 < xs.count ? index + 2 : index + 1
                places += touching(value, xs[index - 1], xs[end], sign: height < 0 ? -1 : 1)
            }
        }
        return places
    }

    /// Halves the interval until its ends touch. A pole and a jump change the sign too, but there the
    /// values do not become small.
    private func crossing(of value: (Double) -> Double, _ a: Double, _ b: Double) -> Double? {
        var (left, right) = (a, b)
        var (low, high) = (value(a), value(b))
        let scale = max(abs(low), abs(high))
        for _ in 0..<200 {
            var middle = left + (right - left) / 2
            guard middle > left, middle < right else { break }
            var height = value(middle)
            if height == 0 { return isHole(middle, value) ? nil : simplest(middle) { value($0) == 0 } }
            if height.isNaN { // perhaps only here
                middle = left + (right - left) * 0.37
                height = value(middle)
                guard middle > left, middle < right, !height.isNaN else { return nil }
                if height == 0 { return isHole(middle, value) ? nil : middle }
            }
            if (height < 0) == (low < 0) { (left, low) = (middle, height) } else { (right, high) = (middle, height) }
        }
        guard max(abs(low), abs(high)) <= 1e-3 * scale else { return nil }
        let best = abs(low) < abs(high) ? left : right
        guard !isHole(best, value) else { return nil }
        return simplest(best) { abs(value($0)) <= min(abs(low), abs(high)) }
    }

    /// Where the curve comes closest to 0 from one side, if it reaches it. It may also cross twice there.
    /// `dust` is what rounding can leave of 0.
    private func touching(_ value: (Double) -> Double, _ a: Double, _ b: Double, sign: Double, dust: Double = 0) -> [Double] {
        let place = highest(a, b) { -sign * value($0) }
        let height = value(place)
        if abs(height) > dust, (height < 0) != (sign < 0) {
            return [crossing(of: value, a, place), crossing(of: value, place, b)].compactMap { $0 }
        }
        let scale = max(abs(value(a)), abs(value(b)))
        guard abs(height) <= max(1e-7 * scale, dust), !isHole(place, value) else { return [] }
        return [place]
    }

    private func zeroAtEdge(_ value: (Double) -> Double, inside: Int, outside: Int, _ heights: [Double]) -> [Double] {
        guard let edge = edge(of: value, inside: inside, outside: outside) else { return [] }
        let height = value(edge)
        if abs(height) <= 1e-6 * abs(heights[inside]) { return [edge] }
        guard (height < 0) != (heights[inside] < 0) else { return [] }
        return [crossing(of: value, min(edge, xs[inside]), max(edge, xs[inside]))].compactMap { $0 }
    }

    // MARK: Lowest and highest points

    private func extremes(of line: Line, isMaximum: Bool) -> [Double] {
        let sign = isMaximum ? 1.0 : -1
        func height(_ index: Int) -> Double? {
            line.heights.indices.contains(index) && line.heights[index].isFinite ? sign * line.heights[index] : nil
        }
        let value: (Double) -> Double = { sign * line.value($0) }

        var places: [Double] = []
        for index in xs.indices {
            guard places.count <= Self.maximumCount else { break }
            guard let here = height(index) else { continue }
            for step in [-1, 1] where xs.indices.contains(index + step) && height(index + step) == nil {
                guard let inner = height(index - step) else { continue }
                if let place = extremeEdge(value, index, step: step, inner: inner) { places.append(place) }
            }
            guard let before = height(index - 1), let after = height(index + 1), here > before, here >= after else { continue }
            var end = index + 1
            var lowest = min(before, after)
            if here == after {
                guard let next = height(index + 2), next < here else { continue }
                end += 1
                lowest = min(before, next)
            }
            // Less is only rounding.
            guard here - lowest > 1e-13 * abs(here) else { continue }
            let place = highest(xs[index - 1], xs[end], value)
            if isSmooth(value, at: place, drop: value(place) - lowest), !isHole(place, value),
               !(here == after && value(place) == here) { places.append(place) }
        }
        return places
    }

    /// A curve that begins or ends somewhere has its lowest or highest point there. `index` is the last sample
    /// on it and `inner` the height of the one before.
    private func extremeEdge(_ value: (Double) -> Double, _ index: Int, step: Int, inner: Double) -> Double? {
        guard let edge = edge(of: value, inside: index, outside: index + step) else { return nil }
        let height = value(edge)
        let drop = height - inner
        let near = value(edge + (xs[index - step] - edge) * 1e-6)
        guard height >= value(xs[index]), drop > 1e-13 * abs(inner), abs(near - height) <= 0.01 * drop else { return nil }
        return edge
    }

    /// False at a pole or jump: there the neighbors are far away however near they are.
    private func isSmooth(_ value: (Double) -> Double, at place: Double, drop: Double) -> Bool {
        let height = value(place)
        guard height.isFinite else { return false }
        return [-1.0, 1].allSatisfy { abs(value(place + $0 * 1e-6 * width) - height) <= 0.01 * drop }
    }

    /// The highest place between `a` and `b` by golden section, then more exactly by where the slope is 0.
    private func highest(_ a: Double, _ b: Double, _ value: (Double) -> Double) -> Double {
        func known(_ x: Double) -> Double {
            let height = value(x)
            return height.isNaN ? -.infinity : height
        }
        let ratio = (5.0.squareRoot() - 1) / 2
        var (left, right) = (a, b)
        var x1 = right - ratio * (right - left), x2 = left + ratio * (right - left)
        var (y1, y2) = (known(x1), known(x2))
        for _ in 0..<80 where right - left > 1e-17 {
            if y1 > y2 {
                (right, x2, y2) = (x2, x1, y1)
                x1 = right - ratio * (right - left)
                y1 = known(x1)
            } else {
                (left, x1, y1) = (x1, x2, y2)
                x2 = left + ratio * (right - left)
                y2 = known(x2)
            }
        }
        var place = y1 > y2 ? x1 : x2
        let top = max(y1, y2)

        let exact = flat(around: place, value)
        if let exact, value(exact) >= top - 4 * top.ulp { place = exact }
        let best = value(place)
        return simplest(place) { value($0) >= best }
    }

    /// Near the top a curve changes less than its numbers can show. Its slope still does.
    private func flat(around place: Double, _ value: (Double) -> Double) -> Double? {
        let step = 0.05 * width
        func slope(_ x: Double) -> Double {
            8 * (value(x + step) - value(x - step)) - (value(x + 2 * step) - value(x - 2 * step))
        }
        var (left, right) = (place - 0.3 * width, place + 0.3 * width)
        guard slope(left) > 0, slope(right) < 0 else { return nil }
        for _ in 0..<50 {
            let middle = (left + right) / 2
            if slope(middle) > 0 { left = middle } else { right = middle }
        }
        return (left + right) / 2
    }

    // MARK: Places

    /// The number with the fewest digits near `place` that is as good: 1 instead of 0.9999999999999999.
    private func simplest(_ place: Double, isAsGood: (Double) -> Bool) -> Double {
        for unit in units {
            let candidate = round(place, unit)
            if abs(candidate - place) <= 1e-5 * xSpan, isAsGood(candidate) { return candidate }
        }
        return place
    }

    private var units: [Int] {
        let size = Int(floor(log10(xSpan)))
        return Array(stride(from: size - 3, through: size - 10, by: -1))
    }

    /// To a multiple of ten to the power `unit`.
    private func round(_ x: Double, _ unit: Int) -> Double {
        let factor = pow(10, Double(abs(unit)))
        return unit < 0 ? (x * factor).rounded() / factor : (x / factor).rounded() * factor
    }

    /// The curve may be missing exactly one point there, as `sin(x)/x` at 0.
    private func isHole(_ place: Double, _ value: (Double) -> Double) -> Bool {
        guard let middle = units.dropFirst(3).first else { return false }
        let candidate = round(place, middle)
        return abs(candidate - place) <= 1e-8 * xSpan && value(candidate).isNaN
    }

    /// The last place where the curve is defined, if it belongs to the curve: 0 for `sqrt(x)`, none for `ln(x)`.
    private func edge(of value: (Double) -> Double, inside: Int, outside: Int) -> Double? {
        var (inner, outer) = (xs[inside], xs[outside])
        for _ in 0..<200 {
            let middle = inner + (outer - inner) / 2
            guard middle != inner, middle != outer else { break }
            if value(middle).isFinite { inner = middle } else { outer = middle }
        }
        if let exact = units.lazy.map({ round(inner, $0) }).first(where: { abs($0 - inner) <= 1e-12 * max(xSpan, abs(inner)) }) {
            return value(exact).isFinite ? exact : nil
        }
        return inner
    }
}
