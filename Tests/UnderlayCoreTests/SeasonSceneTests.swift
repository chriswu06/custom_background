import Foundation
import Testing
@testable import UnderlayCore

@Suite struct SeasonSceneTests {
    private let scene = SeasonScene(width: 252, height: 52)
    private let times = stride(from: 0.0, to: 900, by: 1.7)

    @Test func piecesStayInTheStrip() {
        for time in times {
            let pieces = scene.falling(count: 14, duration: 7...12, sway: 6, at: time)
            #expect(pieces.count == 14)
            for piece in pieces {
                #expect((0...252).contains(piece.x) && (0...52).contains(piece.y))
                #expect((0...1).contains(piece.opacity))
            }
        }
    }

    /// Nothing jumps at 30 pictures a second, except a piece that starts again from the top while it is invisible.
    @Test func piecesFallSmoothly() {
        var before = scene.falling(count: 14, duration: 7...12, sway: 6, at: 100)
        for step in 1...900 {
            let now = scene.falling(count: 14, duration: 7...12, sway: 6, at: 100 + Double(step) / 30)
            for (old, new) in zip(before, now) {
                if new.y < old.y {
                    #expect(old.opacity < 0.05 && new.opacity < 0.05)
                } else {
                    #expect(new.y - old.y < 0.5 && abs(new.x - old.x) < 0.5)
                }
            }
            before = now
        }
    }

    @Test func piecesDoNotFallInStep() {
        let heights = Set(scene.falling(count: 14, duration: 7...12, sway: 6, at: 300).map { Int($0.y) })
        #expect(heights.count > 7)
    }

    @Test func dropsLandOnTheGroundAndLeaveARing() {
        var hasFalling = false, hasRing = false
        for time in times {
            for drop in scene.rain(count: 9, ground: 20, at: time) {
                switch drop {
                case .falling(let x, let y): hasFalling = true; #expect((0...252).contains(x) && (0...20).contains(y))
                case .ring(let x, let progress): hasRing = true; #expect((0...252).contains(x) && (0...1).contains(progress))
                }
            }
        }
        #expect(hasFalling && hasRing)
    }

    @Test func somethingRollsAcrossNowAndThen() throws {
        let rolls = stride(from: 0.0, to: SeasonScene.rollPause * 3, by: 0.1).map { scene.roll(radius: 1.5...5, at: $0) }
        let share = Double(rolls.count { $0 != nil }) / Double(rolls.count)
        #expect(share > 0.05 && share < 0.3)
        #expect(rolls.first! == nil) // not the moment the overlay opens
        let first = rolls.drop { $0 == nil }.prefix { $0 != nil }.compactMap(\.self)
        let start = try #require(first.first), end = try #require(first.last)
        // It comes from outside and leaves completely.
        #expect(min(start.x, end.x) < 0 && max(start.x, end.x) > 252)
        #expect(start.radius < 1.6 && end.radius > 4.9)
        // Rolling without slipping: a full turn moves it by its circumference.
        let ball = scene.roll(radius: 4...4, at: SeasonScene.rollPause - 5), later = scene.roll(radius: 4...4, at: SeasonScene.rollPause - 4)
        if let ball, let later { #expect(abs(abs(later.x - ball.x) - abs(later.angle - ball.angle) * 4) < 0.01) }
    }

    @Test func plantsGrowOnceAndStay() {
        for index in 0..<12 {
            #expect(SeasonScene.growth(index, at: 0) == 0)
            let sizes = times.map { SeasonScene.growth(index, at: $0) }
            #expect(sizes == sizes.sorted())
            #expect(sizes.last == 1)
        }
    }

    @Test func pilesGrowAndBlowAway() {
        let sizes = stride(from: 0.0, to: 1200, by: 0.5).map { SeasonScene.pile(0, at: $0) }
        #expect(sizes.allSatisfy { (0...1).contains($0) })
        #expect(sizes.max()! > 0.95)
        #expect(sizes.dropFirst(600).min()! < 0.05)
        #expect(zip(sizes, sizes.dropFirst()).allSatisfy { abs($1 - $0) < 0.2 })
    }

    /// For Reduce Motion and Low Power Mode.
    @Test func theStillSceneIsComplete() {
        let time = SeasonScene.still
        #expect(scene.roll(radius: 4...4, at: time) == nil)
        for index in 0..<12 { #expect(SeasonScene.growth(index, at: time) == 1) }
        for index in 0..<4 { #expect(SeasonScene.pile(index, at: time) > 0.6) }
        #expect(scene.falling(count: 14, duration: 7...12, sway: 6, at: time).count { $0.opacity > 0.5 } > 6)
    }

    @Test func nothingGoesWrongWithoutRoom() {
        let tiny = SeasonScene(width: 0, height: 52)
        for time in [0.0, 50, 1e9] {
            #expect(tiny.falling(count: 3, duration: 7...12, sway: 6, at: time).allSatisfy { $0.x == 0 && $0.y.isFinite })
            _ = tiny.rain(count: 3, ground: 20, at: time)
            _ = tiny.roll(radius: 1...5, at: time)
        }
    }
}
