import CoreGraphics
import Foundation
import Testing
@testable import UnderlayCore

private let size = CGSize(width: 800, height: 400)

private func program(_ text: String, angle: AngleUnit = .radians) -> MathProgram {
    var sheet = Worksheet()
    return sheet.solve(["y = " + text], angle: angle)[0].curve!
}

/// The home view, moved a little so that no sample falls on a round number.
private var shifted: GraphViewport {
    var view = GraphViewport.home
    view.pan(by: CGSize(width: 0.37, height: 0.21))
    view.zoom(by: 1.0137, axes: .both, around: .zero, in: size)
    return view
}

private func sample(_ text: String, view: GraphViewport = .home, angle: AngleUnit = .radians) -> [[CGPoint]] {
    CurveSampler(viewport: view, size: size).segments(of: program(text, angle: angle))
}

private func x(_ point: CGPoint, _ view: GraphViewport) -> Double { view.point(at: point, in: size).x }
private func y(_ point: CGPoint, _ view: GraphViewport) -> Double { view.point(at: point, in: size).y }

@Suite struct CalculatorCurveTests {
    @Test(arguments: ["x", "x^2 - 3", "5", "x^9", "100sin(x)", "1000000x", "sin(x)", "abs(x)", "arctan(1000x)", "arctan(1000000x)", "e^x", "cbrt(x)", "x^(1/3)",
                      "-x^9 + 100x^3", "1/(1+x^2)", "1/(0.00001 + x^2)", "sqrt(abs(x))", "tanh(500x)", "|x|^0.1", "sin(x^2)", "x/sqrt(x^2 + 0.000001)"])
    func continuousCurvesAreOnePiece(text: String) {
        for view in [GraphViewport.home, shifted] {
            let segments = sample(text, view: view)
            #expect(segments.count == 1)
            #expect(segments[0].first!.x <= 0 && segments[0].last!.x >= size.width)
        }
    }

    /// Both ends at the gap leave the view, and no piece crosses it.
    @Test(arguments: [
        ("1/x", [0.0]), ("1/(x-1.2345)", [1.2345]), ("tan(x)", [-2.5, -1.5, -0.5, 0.5, 1.5, 2.5].map { $0 * .pi }),
        ("1/x^2", [0]), ("-3/(x^2-4)", [-2, 2]), ("ln(|x|)", [0]), ("sec(x)", [-2.5, -1.5, -0.5, 0.5, 1.5, 2.5].map { $0 * .pi }), ("0.001/x", [0]), ("1/(x+3)+x", [-3]),
    ] as [(String, [Double])])
    func polesBreakTheCurve(text: String, poles: [Double]) {
        for view in [GraphViewport.home, shifted] {
            let segments = sample(text, view: view)
            #expect(segments.count == poles.count + 1)
            guard segments.count == poles.count + 1 else { continue }
            for (index, pole) in poles.enumerated() {
                let before = segments[index].last!, after = segments[index + 1].first!
                #expect(abs(x(before, view) - pole) < 1e-6 && abs(x(after, view) - pole) < 1e-6)
                #expect(before.x <= after.x)
                #expect(before.y < 0 || before.y > size.height, "\(text) stops inside the view before \(pole)")
                #expect(after.y < 0 || after.y > size.height, "\(text) starts inside the view after \(pole)")
            }
        }
    }

    @Test(arguments: [("floor(x)", 1.0), ("ceil(x)", 1), ("round(x)", 1), ("mod(x, 1)", 1), ("floor(x/2)", 2), ("x - floor(x)", 1)])
    func jumpsAreNotJoined(text: String, distance: Double) {
        for var view in [GraphViewport.home, shifted] {
            view.zoom(by: 0.25, axes: .y, around: CGPoint(x: 400, y: 200), in: size) // all steps in view
            let segments = sample(text, view: view)
            let expected = 20 / distance
            #expect(abs(Double(segments.count) - expected) <= 2)
            for segment in segments {
                for (a, b) in zip(segment, segment.dropFirst()) { #expect(abs(a.y - b.y) < 3) }
            }
        }
        #expect(sample("x/|x|").count == 2)
        #expect(sample("0.2floor(x)").count >= 20) // small jumps too: 8 points high
        #expect(sample("100x + 5floor(x/4)").count >= 1)
    }

    @Test func curvesReachTheEdgeOfTheirDomain() {
        for view in [GraphViewport.home, shifted] {
            let root = sample("sqrt(x)", view: view)
            #expect(root.count == 1)
            #expect(abs(x(root[0][0], view)) < 1e-6 && abs(y(root[0][0], view)) < 1e-3)

            let circle = sample("sqrt(4 - x^2)", view: view)
            #expect(circle.count == 1)
            #expect(abs(x(circle[0].first!, view) + 2) < 1e-6 && abs(x(circle[0].last!, view) - 2) < 1e-6)
            #expect(abs(y(circle[0].first!, view)) < 1e-3)

            let log = sample("ln(x)", view: view)
            #expect(log.count == 1 && log[0][0].y > size.height)

            let arc = sample("asin(x)", view: view)
            #expect(abs(y(arc[0].last!, view) - .pi / 2) < 1e-3)
        }
        #expect(sample("sqrt(x)", view: shifted).allSatisfy { $0.count > 100 })
    }

    @Test func aMissingPointLeavesNoVisibleGap() {
        for segments in [sample("sin(x)/x"), sample("sin(x)/x", view: shifted), sample("(x^2-1)/(x-1)")] {
            #expect(segments.count <= 2)
            guard segments.count == 2 else { continue }
            #expect(hypot(segments[0].last!.x - segments[1].first!.x, segments[0].last!.y - segments[1].first!.y) < 0.5)
        }
    }

    @Test func undefinedOrFarAwayCurves() {
        #expect(sample("sqrt(-1 - x^2)").isEmpty)
        #expect(sample("0/0 + x").isEmpty)
        let far = sample("x^2 + 1000")
        #expect(far.allSatisfy { $0.allSatisfy { $0.y < 0 } })
        for segment in sample("e^(e^(x^2))") + sample("10^300 x") { #expect(segment.allSatisfy { $0.y.isFinite && abs($0.y) < 1e6 }) }
    }

    @Test func degreesAreUsed() {
        var view = GraphViewport.home
        view.zoom(by: 1.0 / 45, axes: .x, around: CGPoint(x: 400, y: 200), in: size) // ±450°
        let segments = sample("tan(x)", view: view, angle: .degrees)
        #expect(segments.count == 5 || segments.count == 7) // the outer poles are at the very edge
        #expect(abs(x(segments[2].last!, view) - 90) < 1e-3 || abs(x(segments[2].last!, view) + 90) < 1e-3 || segments.count == 7)
    }

    /// The drawn line stays within half a pixel of the curve everywhere in view.
    @Test(arguments: ["x^2 - 3", "sin(x)", "100sin(x)", "x^9", "sin(5x)", "sin(x^2)", "1/x", "tan(x)", "sqrt(x)", "ln(x)", "sqrt(4-x^2)", "e^(-x^2)*5", "x!", "x^x", "|sin(3x)|", "cbrt(x)"])
    func theLineFollowsTheCurve(text: String) {
        let program = program(text)
        for view in [GraphViewport.home, shifted] {
            for segment in CurveSampler(viewport: view, size: size).segments(of: program) {
                for (a, b) in zip(segment, segment.dropFirst()) {
                    #expect(a.x <= b.x)
                    let middle = CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2)
                    guard middle.x > 0, middle.x < size.width, a.y > 0, a.y < size.height, b.y > 0, b.y < size.height else { continue }
                    let exact = view.position(of: GraphPoint(x: 0, y: program.value(at: x(middle, view))), in: size).y
                    // A steep line may be off by much in height while it is right beside the curve.
                    #expect(abs(exact - middle.y) < 0.5 || b.x - a.x < 0.5, "\(text) at \(x(middle, view))")
                }
            }
        }
    }

    @Test func wildCurvesStayAffordable() {
        for text in ["sin(1000x)", "sin(1/x)", "tan(100x)", "floor(1000x)", "x sin(1/x)", "mod(x, 0.001)"] {
            let points = sample(text).reduce(0) { $0 + $1.count }
            #expect(points < 60_000, "\(text) has \(points) points")
        }
    }

    @Test func anEmptyGraphHasNoCurves() {
        #expect(CurveSampler(viewport: .home, size: .zero).segments(of: program("x")).isEmpty)
    }

    /// The same places on the plane are sampled while the view moves, so that nothing flickers.
    @Test func samplesDoNotMoveWithTheView() {
        var view = GraphViewport.home
        let before = Set(sample("5", view: view)[0].map { (x($0, view) * 1e6).rounded() })
        view.pan(by: CGSize(width: 13.4, height: 0))
        let after = sample("5", view: view)[0].map { (x($0, view) * 1e6).rounded() }
        #expect(after.filter(before.contains).count > 700)
    }
}
