import Foundation
import simd
import Testing
@testable import UnderlayCore

@Suite(.serialized) struct MoldShapeTests {
    @Test(arguments: MoldShapeID.allCases)
    func eachShapeStandsOnTheTurntableInsideTheGrid(_ shape: MoldShapeID) {
        let target = shape.target
        #expect(target.volume > 500, "\(shape) is too small")
        let n = MoldGrid.size
        var lowest = n, sides = false
        for z in 0..<n {
            for y in 0..<n {
                for x in 0..<n where target.isSolid(x, y, z) {
                    lowest = min(lowest, y)
                    if x <= 1 || z <= 1 || x >= n - 2 || z >= n - 2 || y >= n - 2 { sides = true }
                }
            }
        }
        #expect(lowest == MoldGrid.floor, "\(shape) doesn't stand on the turntable")
        #expect(!sides, "\(shape) touches the grid's edge")
    }

    @Test func shapesComeOutTheSameEachTime() {
        // A change here changes every player's Dailies: keep these unless the shapes are meant to change.
        #expect(MoldShapeID.ball.target == MoldShapeID.ball.target)
        #expect(MoldShapeID.star.target.fingerprint == MoldShapeID.star.target.fingerprint)
    }

    @Test func theLibraryHasFiveEasyAndFiveMedium() {
        #expect(MoldLibrary.shapes(.easy) == [.ball, .cube, .donut, .mug, .heart])
        #expect(MoldLibrary.shapes(.medium) == [.apple, .mushroom, .snowman, .star, .bell])
        #expect(MoldLibrary.shapes(.hard).isEmpty)
    }
}

@Suite(.serialized) struct MoldClayTests {
    @Test(arguments: MoldShapeID.allCases)
    func theStartingBallHoldsAsMuchClayAsTheTarget(_ shape: MoldShapeID) {
        let target = shape.target.volume
        let lump = MoldGrid.lump(volume: target).volume
        #expect(lump >= target)
        #expect(Double(lump) < Double(target) * 1.08)
    }

    @Test(arguments: MoldShapeID.allCases)
    func noShapeIsMatchedBeforeTheClayIsTouched(_ shape: MoldShapeID) {
        let target = shape.target
        #expect(MoldScore(clay: MoldGrid.lump(volume: target.volume), target: target).points() < 85, "\(shape)")
    }

    @Test func pushingPressesTheSurfaceIn() {
        var clay = MoldGrid.ball(volume: 6000)
        // The top of the ball, straight down the middle.
        let top = stride(from: MoldGrid.size - 1, through: MoldGrid.floor, by: -1).first(where: { clay.isSolid(24, $0, 24) }) ?? 0
        let before = clay.volume
        for _ in 0..<4 { clay.apply(MoldStroke(tool: .push, x: 24 * 16, y: top * 16, z: 24 * 16, dx: 0, dy: -32, dz: 0)) }
        #expect(!clay.isSolid(24, top, 24))
        #expect(clay.volume < before)
    }

    @Test func pinchingDrawsClayOut() {
        var clay = MoldGrid.ball(volume: 6000)
        let side = (0..<MoldGrid.size).reversed().first(where: { clay.isSolid($0, 12, 24) }) ?? 0
        for i in 0..<3 { clay.apply(MoldStroke(tool: .pinch, x: (side + i) * 16, y: 12 * 16, z: 24 * 16, dx: 32, dy: 0, dz: 0)) }
        #expect(clay.isSolid(side + 2, 12, 24))
    }

    @Test func theSameStrokesGiveTheSameClay() {
        let strokes = (0..<40).map { i in
            MoldStroke(tool: MoldStroke.Tool.allCases[i % 3], x: 300 + i * 7, y: 120 + i * 3, z: 380 - i * 5, dx: (i % 7) * 9 - 27, dy: 20 - i, dz: i * 2 - 30)
        }
        var a = MoldGrid.ball(volume: 6000), b = MoldGrid.ball(volume: 6000)
        for stroke in strokes { a.apply(stroke) }
        for stroke in strokes { b.apply(stroke) }
        #expect(a == b)
        #expect(a.fingerprint == b.fingerprint)
        #expect(a != MoldGrid.ball(volume: 6000))
    }

    @Test func aFastDragIsLimitedToTwoCellsAStep() {
        let move = MoldStroke(tool: .push, x: 0, y: 0, z: 0, dx: 3000, dy: -4000, dz: 0).limitedMove
        #expect(abs(move.x) <= 32 && abs(move.y) <= 32)
        #expect(move.x == 19 && move.y == -25)
        #expect([0, 1, 3, 4, 24, 25, 26, 1_000_000].map(MoldStroke.squareRoot) == [0, 1, 1, 2, 4, 5, 5, 1000])
    }

    @Test func clayNeverGoesBelowTheTurntable() {
        var clay = MoldGrid.ball(volume: 6000)
        for _ in 0..<10 { clay.apply(MoldStroke(tool: .stretch, x: 24 * 16, y: 3 * 16, z: 24 * 16, dx: 0, dy: -32, dz: 0)) }
        for z in 0..<MoldGrid.size {
            for x in 0..<MoldGrid.size {
                for y in 0..<MoldGrid.floor { #expect(clay[x, y, z] == 0) }
            }
        }
    }
}

@Suite(.serialized) struct MoldScoreTests {
    @Test(arguments: MoldShapeID.allCases)
    func theTargetItselfScoresAHundred(_ shape: MoldShapeID) {
        let target = shape.target
        let score = MoldScore(clay: target, target: target)
        #expect(score.shape == 1)
        #expect(score.outline == 1)
        #expect(score.points() == 100)
    }

    @Test func noClayScoresNothing() {
        #expect(MoldScore(clay: MoldGrid(), target: MoldShapeID.cube.target).points() == 0)
    }

    @Test func clayOutsideTheTargetCountsAgainst() {
        let target = MoldShapeID.cube.target
        let ball = MoldGrid.ball(volume: target.volume)
        let score = MoldScore(clay: ball, target: target)
        #expect(score.shape > 0.5 && score.shape < 1)
        #expect(score.outline > 0.5 && score.outline < 1)
        // A ball as wide as the whole grid holds the cube, but most of it is outside.
        let huge = MoldScore(clay: MoldGrid.ball(volume: 40000), target: target)
        #expect(huge.shape < score.shape)
    }

    @Test func pointsAreSeventyThirty() {
        let score = MoldScore(shape: 0.5, outline: 1)
        #expect(score.points() == 65)
        #expect(score.points(MoldWeights(shape: 50, outline: 50)) == 75)
        #expect(MoldScore(shape: 1.2, outline: 1).points() == 100)
    }
}

@Suite(.serialized) struct MoldMeshTests {
    @Test(arguments: [MoldShapeID.ball, .donut, .mug, .star])
    func theSurfaceClosesInTheClayFacingOutward(_ shape: MoldShapeID) {
        let target = shape.target
        let mesh = MoldMesh(target)
        #expect(!mesh.isEmpty)
        #expect(mesh.positions.count == mesh.normals.count)
        #expect(mesh.indices.allSatisfy { Int($0) < mesh.positions.count })
        let volume = Double(mesh.enclosedVolume), cells = Double(target.volume)
        #expect(volume > cells * 0.85 && volume < cells * 1.15, "\(shape): \(volume) against \(cells)")
    }

    @Test func noClayHasNoSurface() {
        #expect(MoldMesh(MoldGrid()).isEmpty)
    }

    @Test func normalsPointOutward() {
        let mesh = MoldMesh(MoldGrid.ball(volume: 6000))
        let middle = mesh.positions.reduce(SIMD3<Float>(repeating: 0), +) / Float(mesh.positions.count)
        let outward = zip(mesh.positions, mesh.normals).filter { simd_dot($0 - middle, $1) > 0 }.count
        #expect(Double(outward) > Double(mesh.positions.count) * 0.99)
    }
}

@Suite(.serialized) struct MoldDailyTests {
    @Test func dayNumbersCountFrom1970() {
        #expect(MoldDaily.day("1970-01-01") == 0)
        #expect(MoldDaily.day("2026-01-01") == 20454)
        #expect(MoldDaily.day("2028-03-01")! - MoldDaily.day("2028-02-28")! == 2)
        #expect(MoldDaily.day("nonsense") == nil)
    }

    @Test func eachDailyIsTwoEasyThenThreeMedium() {
        for offset in 0..<60 {
            let date = taskDate(Date(timeIntervalSince1970: Double(20800 + offset) * 86400 + 43200), in: .utc)
            let shapes = MoldDaily.shapes(for: date)
            #expect(shapes.count == 5)
            #expect(Set(shapes).count == 5)
            #expect(shapes.map(\.difficulty) == [.easy, .easy, .medium, .medium, .medium], "\(date)")
        }
    }

    @Test func aDateAlwaysGetsTheSameShapes() {
        #expect(MoldDaily.shapes(for: "2026-12-15") == MoldDaily.shapes(for: "2026-12-15"))
        let year = (0..<30).map { MoldDaily.shapes(for: String(format: "2027-01-%02d", $0 + 1)) }
        #expect(Set(year.map { $0.map(\.rawValue).joined(separator: ",") }).count > 20)
    }

    @Test func theEasyShapesChangeFromOneDayToTheNext() {
        // With five easy shapes and two a day, yesterday's two are always left out.
        for day in 2...28 {
            let date = String(format: "2027-02-%02d", day), before = String(format: "2027-02-%02d", day - 1)
            let today = Set(MoldDaily.shapes(for: date).prefix(2)), yesterday = Set(MoldDaily.shapes(for: before).prefix(2))
            #expect(today.isDisjoint(with: yesterday), "\(before) → \(date)")
        }
    }
}

extension Calendar {
    fileprivate static var utc: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }
}

@MainActor @Suite(.serialized) struct MoldGameTests {
    @MainActor final class Box { var now = nycDate(2026, 12, 15, 12, 0) }

    let box = Box()
    let file = FileManager.default.temporaryDirectory.appending(path: "mold-\(UUID().uuidString)/mold.json")

    private func makeGame() -> MoldGame { MoldGame(file: file, calendar: { .nyc }, now: { [box] in box.now }) }

    @Test func theDailyIsPlayedOnceShapeByShape() {
        let game = makeGame()
        #expect(game.today == "2026-12-15")
        let shapes = MoldDaily.shapes(for: "2026-12-15")
        for (index, shape) in shapes.enumerated() {
            game.startDaily()
            #expect(game.phase == .playing)
            #expect(game.round?.shape == shape)
            #expect(game.timeLeft == 60)
            box.now += 20
            game.finish()
            guard case .finished(let result) = game.phase else { Issue.record("not finished"); return }
            #expect(result.timeLeft == 40)
            #expect(result.points > 0)
            #expect(game.todaysDaily.results.count == index + 1)
        }
        #expect(game.todaysDaily.isDone)
        game.goHome()
        game.startDaily()
        #expect(game.phase == .home)
        #expect(game.streak == 1)
    }

    @Test func theTimeRunningOutEndsTheShape() {
        let game = makeGame()
        game.startDaily()
        box.now += 59
        game.tick()
        #expect(game.phase == .playing)
        box.now += 2
        game.tick()
        guard case .finished(let result) = game.phase else { Issue.record("not finished"); return }
        #expect(result.timeLeft == 0)
    }

    @Test func aShapeLeftWhenUnderlayQuitsCountsNothing() throws {
        let game = makeGame()
        game.startDaily()
        // Quit here; a new game reads the file.
        let again = makeGame()
        #expect(again.todaysDaily.results.count == 1)
        #expect(again.todaysDaily.results[0].points == 0)
        again.startDaily()
        #expect(again.round?.shape == MoldDaily.shapes(for: "2026-12-15")[1])
    }

    @Test func resultsAreKeptByDate() {
        let game = makeGame()
        game.startDaily()
        game.finish()
        box.now += 86400
        game.checkDay()
        #expect(game.today == "2026-12-16")
        #expect(game.todaysDaily.results.isEmpty)
        #expect(makeGame().records.daily["2026-12-15"]?.results.count == 1)
    }

    @Test func endlessHasNoTimerAndKeepsTheBest() {
        let game = makeGame()
        game.startEndless(.cube)
        #expect(game.timeLeft == nil)
        box.now += 3600
        game.tick()
        #expect(game.phase == .playing)
        game.finish()
        let points = game.records.best(.cube)
        #expect(points != nil)
        game.startEndless()
        #expect(game.round?.shape != .cube)
        #expect(game.records.daily.isEmpty)
    }

    @Test func strokesChangeTheClay() {
        let game = makeGame()
        game.startEndless(.ball)
        let before = game.round!.clay
        game.apply(MoldStroke(tool: .push, x: 24 * 16, y: 20 * 16, z: 24 * 16, dx: 0, dy: -32, dz: 0))
        #expect(game.round!.clay != before)
        #expect(game.round!.strokes.count == 1)
    }

    @Test func theStreakCountsFinishedDailies() {
        var records = MoldRecords()
        for date in ["2026-12-12", "2026-12-13", "2026-12-14"] {
            var daily = MoldDailyResult(shapes: MoldDaily.shapes(for: date))
            daily.results = daily.shapes.map { MoldResult(shape: $0, score: MoldScore(shape: 1, outline: 1)) }
            records.daily[date] = daily
        }
        #expect(records.streak(today: "2026-12-15") == 3)
        #expect(records.streak(today: "2026-12-14") == 3)
        #expect(records.streak(today: "2026-12-16") == 0)
        #expect(records.daily["2026-12-14"]?.points == 500)
    }

    @Test func anEditedFileCantCrashIt() throws {
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        let huge = Int.max
        let result = #"{"shape":"ball","score":{"shape":1e300,"outline":-1e300},"weights":{"shape":\#(huge),"outline":\#(huge)},"timeLeft":1e308}"#
        let json = #"{"version":1,"endlessBest":{"ball":\#(huge)},"daily":{"99999999999999999-01-01":{"shapes":["ball"],"results":[\#(result)]},"2026-12-14":{"shapes":["ball"],"results":[\#(result)]}}}"#
        try Data(json.utf8).write(to: file)
        let game = makeGame()
        #expect(game.canSave)
        #expect(game.streak == 1)
        #expect(game.records.daily["2026-12-14"]?.points == 0)
        #expect(MoldDaily.day("99999999999999999-01-01") == nil)
        #expect(MoldScore(shape: .infinity, outline: .nan).points() == 0)
        #expect(MoldScore(shape: 1, outline: 1).points(MoldWeights(shape: huge, outline: huge)) == 100)
    }

    @Test func savingReplacesALinkInsteadOfWritingThroughIt() throws {
        let folder = file.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        // Records Underlay can read, so that it would save to them.
        let other = folder.appending(path: "other.json"), theirs = #"{"version":1,"daily":{},"endlessBest":{}}"#
        try Data(theirs.utf8).write(to: other)
        try FileManager.default.createSymbolicLink(at: file, withDestinationURL: other)
        let game = makeGame()
        game.startEndless(.cube)
        game.finish()
        #expect(game.canSave && game.records.best(.cube) != nil)
        #expect(try String(contentsOf: other, encoding: .utf8) == theirs)
        #expect((try? FileManager.default.destinationOfSymbolicLink(atPath: file.path(percentEncoded: false))) == nil)
    }

    @Test func aFileThatCantBeReadIsLeftAlone() throws {
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("not json".utf8).write(to: file)
        let game = makeGame()
        #expect(!game.canSave)
        #expect(game.problem != nil)
        game.startDaily()
        #expect(game.phase == .home)
        #expect(try String(contentsOf: file, encoding: .utf8) == "not json")
    }
}
