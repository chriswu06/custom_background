import Foundation
import Testing
@testable import UnderlayCore

@Suite struct CalculatorDisplayTests {
    // MARK: Numbers

    @Test(arguments: [
        (0.1 + 0.2, "0.3"), (0, "0"), (-0.0, "0"), (5, "5"), (-2.5, "-2.5"), (1.0 / 3, "0.333333"), (2.0 / 3, "0.666667"), (9.6, "9.6"),
        (1234567, "1234567"), (123456789.125, "123456789.125"), (999999999999999, "999999999999999"), (1e15, "1e15"), (-1.5e20, "-1.5e20"),
        (2432902008176640000, "2.432902e18"), (6.02214076e23, "6.022141e23"), (0.001, "0.001"), (0.0001234, "0.000123"), (0.0000123, "1.23e-5"),
        (1.6e-19, "1.6e-19"), (-1e-7, "-1e-7"), (0.00001, "0.00001"), (0.9999999, "1"), (9.9999999e-10, "1e-9"), (9.99999999e20, "1e21"), (100, "100"), (1e14, "100000000000000"),
        (.nan, "undefined"), (.infinity, "too large"), (-.infinity, "too large"),
    ] as [(Double, String)])
    func sixDecimals(value: Double, text: String) {
        #expect(NumberText.string(value, decimals: 6) == text)
    }

    @Test func otherDecimals() {
        #expect(NumberText.string(2.675, decimals: 2) == "2.68") // what the user typed, not its binary neighbor
        #expect(NumberText.string(0.05, decimals: 1) == "0.1")
        #expect(NumberText.string(0.004, decimals: 2) == "4e-3")
        #expect(NumberText.string(.pi, decimals: 10) == "3.1415926536")
        #expect(NumberText.string(.pi, decimals: 1) == "3.1")
        #expect(NumberText.string(1234.5678, decimals: 2) == "1234.57")
    }

    /// A shown answer can be typed back in.
    @Test func shownNumbersCanBeReadBack() {
        var sheet = Worksheet()
        for value in [1.6e-19, -1.5e20, 0.333333, -42] {
            #expect(sheet.solve([NumberText.string(value, decimals: 6)], angle: .radians)[0].answer == value)
        }
    }

    /// On the graph, dust next to the width of the view is 0, and digits finer than a pixel are noise.
    @Test func coordinates() {
        #expect(NumberText.coordinate(1e-9, decimals: 6, span: 20) == "0")
        #expect(NumberText.coordinate(1.7320508, decimals: 6, span: 20) == "1.732051")
        #expect(NumberText.coordinate(1.7320508, decimals: 3, span: 20) == "1.732")
        #expect(NumberText.coordinate(1e-9, decimals: 6, span: 1e-7) == "1e-9")
        #expect(NumberText.coordinate(123456.789123, decimals: 6, span: 1e6) == "123456.79")
        #expect(NumberText.coordinate(-3, decimals: 6, span: 20) == "-3")
    }

    @Test func pointText() {
        #expect(NumberText.point(GraphPoint(x: -1.5, y: 1e-12), decimals: 6, xSpan: 20, ySpan: 10) == "(-1.5, 0)")
    }

    // MARK: Grid

    @Test func gridStepsAreOneTwoOrFive() {
        #expect(GridScale(unitsPerPoint: 0.025).step == 2) // 1 is 40 points, too close
        #expect(GridScale(unitsPerPoint: 0.01).step == 1)
        #expect(GridScale(unitsPerPoint: 0.05).step == 5)
        #expect(GridScale(unitsPerPoint: 1e-5).step == 0.001)
        #expect(GridScale(unitsPerPoint: 3e6).step == 5e8)
        for exponent in stride(from: -12.0, through: 12, by: 0.1) {
            let scale = GridScale(unitsPerPoint: pow(10, exponent))
            let spacing = scale.step / pow(10, exponent)
            #expect(spacing >= GridScale.minimumSpacing * 0.999 && spacing <= GridScale.minimumSpacing * 2.51)
        }
    }

    @Test func gridLinesAndLabels() {
        let scale = GridScale(unitsPerPoint: 0.001) // step 0.1
        #expect(scale.lines(in: -0.25...0.35).map(scale.label) == ["-0.2", "-0.1", "0", "0.1", "0.2", "0.3"])
        #expect(scale.parts == 5)
        #expect(GridScale(unitsPerPoint: 0.025).parts == 4)
        let far = GridScale(unitsPerPoint: 1e-5)
        #expect(far.label(1000.002) == "1000.002")
        #expect(GridScale(unitsPerPoint: 1e14).label(1e16) == "1e16")
        #expect(GridScale(unitsPerPoint: 1e-12).label(5e-10) == "5e-10")
        #expect(scale.lines(in: 0...Double.infinity).isEmpty)
        // Deep zoom far from 0 must not loop forever on lines that can't be told apart.
        #expect(GridScale(unitsPerPoint: 1e-12).lines(in: 1e9...(1e9 + 1e-9)).count < 100)
    }

    // MARK: View

    private let size = CGSize(width: 800, height: 400)

    @Test func theViewStartsWithEqualScales() {
        let view = GraphViewport.home
        #expect(view.center == GraphPoint(x: 0, y: 0))
        #expect(view.unitsPerPointX == view.unitsPerPointY)
        #expect(view.position(of: GraphPoint(x: 0, y: 0), in: size) == CGPoint(x: 400, y: 200))
        #expect(view.xRange(in: size) == -10...10)
        #expect(view.yRange(in: size) == -5...5)
        #expect(view.position(of: GraphPoint(x: 1, y: 1), in: size) == CGPoint(x: 440, y: 160))
    }

    @Test func zoomingKeepsThePointUnderThePointer() {
        let pointer = CGPoint(x: 600, y: 50)
        var view = GraphViewport.home
        let before = view.point(at: pointer, in: size)
        view.zoom(by: 2, axes: .both, around: pointer, in: size)
        #expect(abs(view.point(at: pointer, in: size).x - before.x) < 1e-12)
        #expect(abs(view.point(at: pointer, in: size).y - before.y) < 1e-12)
        #expect(view.unitsPerPointX == 0.0125)

        view = .home
        view.zoom(by: 2, axes: .x, around: pointer, in: size)
        #expect(view.unitsPerPointX == 0.0125 && view.unitsPerPointY == 0.025)
        #expect(view.center.y == 0)
        view.zoom(by: 0.5, axes: .y, around: pointer, in: size)
        #expect(view.unitsPerPointX == 0.0125 && view.unitsPerPointY == 0.05)
    }

    @Test func panningFollowsThePointer() {
        var view = GraphViewport.home
        view.pan(by: CGSize(width: 40, height: 80))
        #expect(view.position(of: GraphPoint(x: 0, y: 0), in: size) == CGPoint(x: 440, y: 280))
    }

    @Test func zoomHasLimits() {
        var view = GraphViewport.home
        for _ in 0..<500 { view.zoom(by: 10, axes: .both, around: CGPoint(x: 700, y: 20), in: size) }
        #expect(view.unitsPerPointX > 0)
        let range = view.xRange(in: size)
        #expect(range.upperBound > range.lowerBound)
        for _ in 0..<500 { view.zoom(by: 0.1, axes: .both, around: CGPoint(x: 700, y: 20), in: size) }
        #expect(view.xRange(in: size).upperBound.isFinite)
        view.zoom(by: .nan, axes: .both, around: .zero, in: size)
        view.zoom(by: 0, axes: .both, around: .zero, in: size)
        #expect(view.isValid)
    }

    @Test func aDamagedViewIsNotUsed() {
        #expect(!GraphViewport(center: GraphPoint(x: .nan, y: 0), unitsPerPointX: 1, unitsPerPointY: 1).isValid)
        #expect(!GraphViewport(center: GraphPoint(x: 0, y: 0), unitsPerPointX: 0, unitsPerPointY: 1).isValid)
        #expect(GraphViewport.home.isValid)
    }

    // MARK: Sliders

    @Test func sliderValuesSitOnSteps() {
        let range = SliderRange()
        #expect(range == SliderRange(minimum: -10, maximum: 10, step: 0.1))
        #expect(range.snapped(0.30000000000000004) == 0.3)
        #expect(range.snapped(2.3456) == 2.3)
        #expect(range.snapped(50) == 10)
        #expect(SliderRange(minimum: 0, maximum: 1, step: 0.3).snapped(0.95) == 0.9)
        #expect(SliderRange(minimum: 0, maximum: 1, step: 0.3).snapped(1) == 1) // the end can always be reached
        #expect(SliderRange(minimum: 1, maximum: 10, step: 2).snapped(4.2) == 5)
    }

    @Test func sliderRangesCanBeEdited() {
        var range = SliderRange()
        range.setMinimum(5)
        #expect(range.minimum == 5 && range.maximum == 10)
        range.setMaximum(5) // would leave nothing to slide
        #expect(range.maximum == 10)
        range.setMinimum(12)
        #expect(range.minimum == 5)
        range.setStep(0)
        range.setStep(-1)
        range.setStep(.nan)
        range.setStep(100)
        #expect(range.step == 0.1)
        range.setStep(2)
        #expect(range.step == 2)
    }

    @Test func aTypedValueWidensTheRange() {
        #expect(SliderRange().including(25) == SliderRange(minimum: -10, maximum: 25, step: 0.1))
        #expect(SliderRange().including(-12.5) == SliderRange(minimum: -12.5, maximum: 10, step: 0.1))
        #expect(SliderRange().including(3) == SliderRange())
        #expect(SliderRange().including(.nan) == SliderRange())
    }

    @Test func slidingRewritesOnlyTheNumber() {
        #expect(SliderRange.rewrite("a = 2", to: 2.5) == "a = 2.5")
        #expect(SliderRange.rewrite("a=-2", to: 0.3) == "a=0.3")
        #expect(SliderRange.rewrite("  x_1  =  7 ", to: -1) == "  x_1  =  -1")
        #expect(SliderRange.rewrite("a = 2", to: 0.0000001) == "a = 0.0000001")
    }

    @Test func playingBouncesBetweenTheEnds() {
        let range = SliderRange(minimum: 0, maximum: 10, step: 1)
        var run = SliderRun(value: 9, range: range)
        run.advance(by: SliderRun.seconds * 0.2) // 2 of 10: up to the end and 1 back
        #expect(abs(run.value - 9) < 1e-9)
        run.advance(by: SliderRun.seconds * 0.4)
        #expect(abs(run.value - 5) < 1e-9)
        run.advance(by: SliderRun.seconds * 0.7) // down to 0 and 2 up
        #expect(abs(run.value - 2) < 1e-9)
        run.advance(by: SliderRun.seconds * 10.1)
        #expect(range.minimum...range.maximum ~= run.value)
    }
}
