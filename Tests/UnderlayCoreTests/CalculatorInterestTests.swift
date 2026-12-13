import Foundation
import Testing
@testable import UnderlayCore

private typealias Kind = InterestPoint.Kind

private func programs(_ texts: [String], angle: AngleUnit = .radians) -> [MathProgram] {
    var sheet = Worksheet()
    return sheet.solve(texts.map { "y = " + $0 }, angle: angle).map { $0.curve! }
}

/// The home view, and others in which nothing falls on a sample.
private let ranges: [ClosedRange<Double>] = [-10...10, -10.0371...9.8713, -7.77123...13.3217]

private func find(_ texts: String..., x: ClosedRange<Double> = -10...10, y: ClosedRange<Double> = -10...10,
                  angle: AngleUnit = .radians) -> [InterestPoint] {
    InterestFinder(xRange: x, yRange: y).points(of: programs(texts, angle: angle)) ?? []
}

private func xs(_ points: [InterestPoint], _ kind: Kind) -> [Double] {
    points.filter { $0.kinds.contains(kind) }.map(\.point.x).sorted()
}

private func matches(_ found: [Double], _ expected: [Double], tolerance: Double = 1e-7) -> Bool {
    found.count == expected.count && zip(found, expected.sorted()).allSatisfy { abs($0 - $1) <= tolerance }
}

@Suite struct CalculatorInterestTests {
    @Test(arguments: [
        ("x^2 - 3", [-sqrt(3), sqrt(3)]), ("x", [0]), ("x^2", [0]), ("(x-1)^2", [1]), ("x^2 - 2x + 1", [1]), ("(x-sqrt(2))^2", [sqrt(2)]),
        ("x^3", [0]), ("x^4", [0]), ("|x|", [0]), ("|x-1|-2", [-1, 3]), ("sqrt(x)", [0]), ("sqrt(4-x^2)", [-2, 2]), ("sqrt(x^2-2)", [-sqrt(2), sqrt(2)]),
        ("ln(x)", [1]), ("e^x", []), ("e^x - 1", [0]), ("cbrt(x-sqrt(2))", [sqrt(2)]), ("x(x-0.001)(x+0.001)", [-0.001, 0, 0.001]), ("x^(1/3)", [0]), ("(x-1)(x-1.001)", [1, 1.001]), ("(x-2)^2 - 0.0000001", [2 - sqrt(1e-7), 2 + sqrt(1e-7)]),
        ("x^2 + 0.00001", []), ("(x^2-4)/(x-2)", [-2]), ("1000000(x-3)", [3]), ("0.000001(x-3)", [3]), ("x^9 - x", [-1, 0, 1]), ("atan(1000000(x-1))", [1]),
        ("sin(x)", [-3, -2, -1, 0, 1, 2, 3, 4].map { $0 * .pi }), ("1 - cos(x)", [-2, 0, 2, 4].map { $0 * .pi }), ("tan(x)", [-3, -2, -1, 0, 1, 2, 3, 4].map { $0 * .pi }),
        ("sin(x)/x", [-3, -2, -1, 1, 2, 3, 4].map { $0 * .pi }),
    ] as [(String, [Double])])
    func roots(text: String, expected: [Double]) {
        for range in ranges {
            let inside = expected.filter(range.contains)
            let found = find(text, x: range)
            #expect(matches(xs(found, .root), inside), "\(text) in \(range): \(xs(found, .root))")
            #expect(found.filter { $0.kinds.contains(.root) }.allSatisfy { $0.point.y == 0 })
        }
    }

    /// Neither a pole, a jump nor a flat piece on the axis is a root.
    @Test(arguments: ["1/x", "1/x^2", "1/(x-1.2345)", "sec(x)", "csc(x)", "x/|x|", "floor(x)", "floor(x) + 0.5", "floor(x) + 0.0005", "0", "x - x", "max(0, 0x)", "1/x^3",
                      "e^(-x^2)", "e^(10x) / e^(10x)", "x^2/x"])
    func notRoots(text: String) {
        for range in ranges {
            let found = xs(find(text, x: range), .root)
            #expect(found.isEmpty, "\(text) in \(range): \(found)")
        }
    }

    @Test(arguments: [
        ("x^2 - 3", [0], []), ("-x^2 + 4x", [], [2]), ("sin(x)", [-2.5, -0.5, 1.5].map { $0 * .pi }, [-1.5, 0.5, 2.5].map { $0 * .pi }), ("x^3 - 3x", [1], [-1]), ("x^3", [], []), ("x", [], []), ("5", [], []),
        ("|x-1|", [1], []), ("-sqrt(|x|)", [], [0]), ("x^4 + 1", [0], []), ("x^2 + 5.5", [0], []), ("(x-sqrt(2))^2 + 3", [sqrt(2)], []), ("1/(1+x^2)", [], [0]), ("9/(1+10000x^2)", [], [0]),
        ("1/x", [], []), ("1/x^2", [], []), ("tan(x)", [], []), ("-ln|x|", [], []), ("floor(x)", [], []), ("x + 1/x", [1], [-1]), ("x^x", [1 / M_E], [0]), ("max(x, -x, 2)", [], []),
        ("sin(x)^2 + cos(x)^2", [], []), ("e^x", [], []), ("sin(x)/x - 2", [-4.493409457909064, 4.493409457909064], [-7.725251836937707, 7.725251836937707]),
        ("mod(x, 1)", [], []),
    ] as [(String, [Double], [Double])])
    func lowestAndHighestPoints(text: String, minima: [Double], maxima: [Double]) {
        let tolerance = text == "x^x" ? 1e-6 : 1e-7
        for range in ranges.prefix(2) {
            let found = find(text, x: range)
            #expect(matches(xs(found, .minimum), minima, tolerance: tolerance), "\(text) in \(range): \(xs(found, .minimum))")
            #expect(matches(xs(found, .maximum), maxima, tolerance: tolerance), "\(text) in \(range): \(xs(found, .maximum))")
        }
    }

    @Test func endsOfADomainAreLowestOrHighest() {
        for range in ranges {
            #expect(matches(xs(find("sqrt(x-1) + 1", x: range), .minimum), [1]))
            #expect(matches(xs(find("asin(x)", x: range), .minimum), [-1]))
            #expect(matches(xs(find("asin(x)", x: range), .maximum), [1]))
            #expect(xs(find("x ln(x)", x: range), .root) == [1]) // not defined at 0
            #expect(xs(find("x ln(x)", x: range), .maximum) == [])
        }
    }

    @Test func yIntercepts() {
        #expect(find("x^2 - 3").first { $0.kinds.contains(.yIntercept) }?.point == GraphPoint(x: 0, y: -3))
        #expect(xs(find("1/x"), .yIntercept).isEmpty)
        #expect(xs(find("x + 2", x: 1...5), .yIntercept).isEmpty)
        #expect(xs(find("x + 20"), .yIntercept).isEmpty) // above the view
        #expect(xs(find("7"), .yIntercept) == [0])
    }

    @Test(arguments: [
        ("x^2 - 3", "x", [(1 - sqrt(13)) / 2, (1 + sqrt(13)) / 2]), ("x^2", "2x - 1", [1]), ("x^2", "-x^2", [0]), ("sin(x)", "cos(x)", [-2.75, -1.75, -0.75, 0.25, 1.25, 2.25].map { $0 * .pi }),
        ("1/x", "x", [-1, 1]), ("sqrt(x)", "x", [0, 1]), ("sqrt(x)", "x^2", [0, 1]), ("e^x", "x + 1", [0]), ("x", "x + 1", []), ("1/x", "0", []), ("tan(x)", "1/(x-0.5pi)", []),
        ("2", "x", [2]), ("30x", "30x + x - 1", [1]), ("30x", "30x + (x-1)(x-1.001)", [1, 1.001]), ("ln(x)", "x - 1", [1]), ("floor(x)", "x + 0.5", []), ("sqrt(x)", "-sqrt(x)", [0]), ("sqrt(x)", "sqrt(-x)", [0]),
    ] as [(String, String, [Double])])
    func intersections(first: String, second: String, expected: [Double]) {
        for range in ranges.prefix(2) {
            let found = find(first, second, x: range, y: -50...50)
            if first == "tan(x)" { // crosses in every branch, but not at the shared pole
                #expect(xs(found, .intersection).allSatisfy { abs($0 - .pi / 2) > 0.1 })
                continue
            }
            #expect(matches(xs(found, .intersection), expected), "\(first) and \(second) in \(range): \(xs(found, .intersection))")
        }
    }

    @Test func theSameCurveTwiceHasNoIntersections() {
        for pair in [("x^2", "x^2"), ("(x+1)^2", "x^2 + 2x + 1"), ("sin(2x)", "2 sin(x) cos(x)"), ("e^(2x)", "e^x e^x"), ("x", "|x|"), ("sin(x)^2", "1 - cos(x)^2"), ("x^3", "x x x")] {
            for range in ranges {
                let found = find(pair.0, pair.1, x: range)
                #expect(xs(found, .intersection).isEmpty, "\(pair): \(xs(found, .intersection))")
            }
        }
    }

    @Test func everyPairIsCompared() {
        let found = find("x", "2 - x", "3x - 8")
        #expect(Set(found.filter { $0.kinds.contains(.intersection) }.map(\.curves)) == [[0, 1], [1, 2], [0, 2]])
    }

    @Test func pointsInOnePlaceAreMerged() {
        let found = find("x^2")
        #expect(found.count == 1)
        #expect(found.first?.kinds == [.root, .yIntercept, .minimum])
        let crossing = find("x", "-x")
        #expect(crossing.count == 1)
        #expect(crossing.first?.curves == [0, 1])
    }

    @Test func onlyVisiblePointsAreReported() {
        #expect(find("x^2 - 3", x: 0...10, y: -2...2).map(\.point.x) == [find("x^2 - 3").map(\.point.x).max()!])
        #expect(find("sin(x) + 100").isEmpty)
    }

    @Test func crowdedPointsAreLeftOut() {
        #expect(find("sin(1000x)").filter { $0.kinds.contains(.root) }.count <= 1)
        #expect(find("tan(100x)", "x").count <= 4)
        #expect(find("sin(1/x)").count < 400)
    }

    @Test func worksWhenZoomedInAndOut() {
        let root = sqrt(3)
        #expect(matches(xs(find("x^2 - 3", x: (root - 1e-6)...(root + 1.3e-6), y: -1e-5...1e-5), .root), [root], tolerance: 1e-13))
        #expect(matches(xs(find("x^2", "2x-1", x: (1 - 1.1e-4)...(1 + 1e-4), y: 0.999...1.001), .intersection), [1], tolerance: 1e-9))
        #expect(matches(xs(find("x^2 - 10000", x: -1000...1003, y: -20000...20000), .root), [-100, 100]))
        #expect(matches(xs(find("sin(x)", x: -400...400, y: -2...2, angle: .degrees), .root), [-360, -180, 0, 180, 360]))
        #expect(matches(xs(find("sin(x)", x: -400...400, y: -2...2, angle: .degrees), .maximum), [-270, 90], tolerance: 1e-5))
    }

    @Test func theSearchCanBeStopped() {
        #expect(InterestFinder(xRange: -10...10, yRange: -10...10).points(of: programs(["x", "x^2"]), isCancelled: { true }) == nil)
    }

    @Test func badRangesFindNothing() {
        #expect(find("x", x: 0...0).isEmpty)
        #expect(find("x", x: 0...Double.infinity).isEmpty)
    }
}
