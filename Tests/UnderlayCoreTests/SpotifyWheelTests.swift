import CoreGraphics
import Foundation
import Testing
@testable import UnderlayCore

@Suite struct SpotifyWheelTests {
    private let geometry = WheelGeometry(diameter: 200)

    private func point(_ degrees: Double, radius: Double = 70) -> CGPoint {
        // Clockwise from the top, with y pointing down.
        let angle = degrees * .pi / 180
        return CGPoint(x: 100 + radius * sin(angle), y: 100 - radius * cos(angle))
    }

    @Test func findsTheButtonUnderAPoint() {
        #expect(geometry.part(at: CGPoint(x: 100, y: 100)) == .center)
        #expect(geometry.part(at: point(0)) == .menu)
        #expect(geometry.part(at: point(90)) == .next)
        #expect(geometry.part(at: point(180)) == .playPause)
        #expect(geometry.part(at: point(270)) == .previous)
        #expect(geometry.part(at: point(40)) == .menu)
        #expect(geometry.part(at: point(50)) == .next)
        #expect(geometry.part(at: CGPoint(x: 2, y: 2)) == nil)
    }

    @Test func targetsStayLargeEnoughAtTheSmallestSize() {
        let small = WheelGeometry(diameter: WheelGeometry.minDiameter)
        #expect(small.centerDiameter >= 44)
        #expect(small.ringWidth >= 44)
    }

    @Test func turningClockwiseStepsForward() {
        var turn = WheelTurn(start: point(0), in: geometry)
        var steps = 0
        for degrees in stride(from: 1.0, through: 45, by: 1) { steps += turn.move(to: point(degrees), in: geometry) }
        #expect(steps == 3) // 45° at 15° a step
        for degrees in stride(from: 45.0, through: -1, by: -1) { steps += turn.move(to: point(degrees), in: geometry) }
        #expect(steps == 0)
    }

    @Test func crossingTheTopIsSmooth() {
        var turn = WheelTurn(start: point(350), in: geometry)
        #expect(turn.move(to: point(6), in: geometry) == 1)
        var back = WheelTurn(start: point(5), in: geometry)
        #expect(back.move(to: point(349), in: geometry) == -1)
    }

    /// A detent: a finger that trembles on the edge of a step does not flicker between two rows.
    @Test func aStepHoldsUntilTheWheelIsTurnedBackPastItsMiddle() {
        var turn = WheelTurn(start: point(0), in: geometry)
        #expect(turn.move(to: point(16), in: geometry) == 1)
        #expect(turn.move(to: point(14), in: geometry) == 0)
        #expect(turn.move(to: point(16), in: geometry) == 0)
        #expect(turn.move(to: point(-1), in: geometry) == -1)
    }

    @Test func passingOverTheCenterDoesNotSpin() {
        var turn = WheelTurn(start: point(0), in: geometry)
        #expect(turn.move(to: CGPoint(x: 101, y: 103), in: geometry) == 0)
    }

    @Test func scrollingAddsUpToSteps() {
        var scroll = WheelScroll()
        #expect(scroll.add(5, isPrecise: true) == 0)
        #expect(scroll.add(8, isPrecise: true) == 1)
        #expect(scroll.add(-25, isPrecise: true) == -2)
        scroll.reset()
        #expect(scroll.add(1, isPrecise: false) == 1)
        #expect(scroll.add(-3, isPrecise: false) == -3)
    }
}
