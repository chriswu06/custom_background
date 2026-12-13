import CoreGraphics
import Foundation
import Testing
@testable import UnderlayCore

@MainActor
private func model(_ texts: String..., storage: MemoryCalculatorStorage = .init()) -> CalculatorModel {
    let model = CalculatorModel(storage: storage)
    for line in model.lines { model.setText("", of: line.id) }
    while model.lines.count > 1 { model.delete(model.lines[0].id) }
    for (index, text) in texts.enumerated() {
        if index > 0 { model.insertLine(after: model.lines.last!.id) }
        model.setText(text, of: model.lines.last!.id)
    }
    model.graphSize = CGSize(width: 800, height: 400)
    return model
}

@MainActor
@Suite struct CalculatorModelTests {
    // MARK: Lines

    @Test func startsWithAnExample() async {
        let model = CalculatorModel(storage: MemoryCalculatorStorage())
        #expect(model.lines.map(\.text) == ["y = x^2 - 3", "y = a x", "a = 1", "12% of 80"])
        #expect(model.lines.allSatisfy { model.result(of: $0.id)?.error == nil })
        #expect(model.answer(of: model.lines[3].id) == "9.6")
        #expect(model.curves.count == 2)
    }

    @Test func addingAndRemovingLines() {
        let model = model("1", "2")
        let added = model.insertLine(after: model.lines[0].id)
        #expect(model.lines.map(\.text) == ["1", "", "2"] && model.lines[1].id == added)
        #expect(model.removeIfEmpty(model.lines[0].id) == nil) // not empty
        #expect(model.removeIfEmpty(added) == model.lines[0].id)
        #expect(model.lines.map(\.text) == ["1", "2"])
        // From the first line the next one is taken, and one line always stays.
        model.setText("", of: model.lines[0].id)
        let second = model.lines[1].id
        #expect(model.removeIfEmpty(model.lines[0].id) == second)
        model.setText("", of: second)
        #expect(model.removeIfEmpty(second) == nil)
        #expect(model.lines.count == 1)
        model.setText("7", of: second)
        model.delete(second)
        #expect(model.lines.map(\.text) == [""])
    }

    @Test func movingBetweenLines() {
        let model = model("1", "2")
        let ids = model.lines.map(\.id)
        #expect(model.line(1, from: ids[0]) == ids[1])
        #expect(model.line(-1, from: ids[1]) == ids[0])
        #expect(model.line(1, from: ids[1]) == nil)
    }

    @Test func deletingCanBeUndone() {
        let model = model("y = x", "a = 2", "3")
        model.setSliderMaximum(50, of: model.lines[1].id)
        let before = model.lines
        model.delete(before[1].id)
        model.delete(before[0].id)
        #expect(model.lines.map(\.text) == ["3"])
        #expect(model.lastDeleted?.text == "y = x")
        model.undoDelete()
        #expect(model.lines.map(\.text) == ["y = x", "3"])
        model.undoDelete()
        #expect(model.lines == before)
        #expect(model.lastDeleted == nil)
        model.undoDelete()
        #expect(model.lines == before)
        // An empty line is nothing to bring back.
        model.delete(model.insertLine(after: before[0].id))
        #expect(model.lastDeleted == nil)
    }

    @Test func undoingTheLastLineReplacesTheEmptyOne() {
        let model = model("7")
        model.delete(model.lines[0].id)
        model.undoDelete()
        #expect(model.lines.map(\.text) == ["7"])
    }

    @Test func typingWithoutALineStartsOne() {
        let model = model("1")
        let id = model.startLine(with: "5")
        #expect(model.lines.map(\.text) == ["1", "5"] && model.lines[1].id == id)
        model.setText("", of: id)
        #expect(model.startLine(with: "(") == id)
        #expect(model.lines.map(\.text) == ["1", "("])
    }

    @Test func undefinedNamesBecomeSliders() {
        let model = model("y = m x + b", "4")
        model.defineMissing(for: model.lines[0].id)
        #expect(model.lines.map(\.text) == ["y = m x + b", "m = 1", "b = 1", "4"])
        #expect(model.result(of: model.lines[0].id)?.curve?.value(at: 2) == 3)
        model.defineMissing(for: model.lines[0].id)
        #expect(model.lines.count == 4)
    }

    // MARK: What lines show

    @Test func answers() {
        let model = model("1/3", "a = 2", "b = a/3", "y = x", "(1/0, 2)", "1/0", "2+", "(1, 2)", "")
        #expect(model.lines.map { model.answer(of: $0.id) } == ["0.333333", nil, "0.666667", nil, "undefined", "undefined", nil, nil, nil])
        #expect(model.message(of: model.lines[6].id) == "Something is missing after +.")
        #expect(model.message(of: model.lines[0].id) == nil)
        model.decimals = 2
        #expect(model.answer(of: model.lines[0].id) == "0.33")
    }

    @Test func theAngleUnitAppliesAtOnce() {
        let model = model("sin(90)")
        #expect(model.answer(of: model.lines[0].id) == "0.893997")
        model.angle = .degrees
        #expect(model.answer(of: model.lines[0].id) == "1")
    }

    @Test func curvesGetDifferentColors() {
        let model = model("y = x", "a = 3", "y = 2x", "y = 3x", "(1, 2)")
        #expect([0, 2, 3, 4].map { model.lines[$0].color } == [0, 1, 2, 3])
        #expect(model.lines[1].color == nil)
        model.delete(model.lines[2].id) // color 1 is free again
        let added = model.insertLine(after: model.lines.last!.id)
        model.setText("x^2", of: added)
        #expect(model.lines.last!.color == 1)
        model.setColor(5, of: added)
        #expect(model.lines.last!.color == 5)
        // A color stays while the line is being changed.
        model.setText("x^", of: added)
        model.setText("x^3", of: added)
        #expect(model.lines.last!.color == 5)
    }

    @Test func hiddenCurvesAreNotDrawnButStillDefined() {
        let model = model("f(x) = x^2", "f(3)", "(f(1), 2)")
        #expect(model.curves.map(\.line) == [model.lines[0].id])
        #expect(model.plottedPoints.count == 1)
        model.toggleHidden(model.lines[0].id)
        model.toggleHidden(model.lines[2].id)
        #expect(model.curves.isEmpty && model.plottedPoints.isEmpty)
        #expect(model.answer(of: model.lines[1].id) == "9")
    }

    // MARK: Sliders

    @Test func aSliderWritesTheLine() {
        let model = model("a = 2", "3a")
        let id = model.lines[0].id
        #expect(model.slider(of: id) == SliderRange())
        #expect(model.slider(of: model.lines[1].id) == nil)
        model.slide(id, to: 2.3456)
        #expect(model.lines[0].text == "a = 2.3")
        #expect(model.answer(of: model.lines[1].id) == "6.9")
        model.setText("a = 40", of: id)
        #expect(model.slider(of: id)?.maximum == 40)
        model.setSliderMinimum(0, of: id)
        model.setSliderStep(5, of: id)
        model.slide(id, to: 12)
        #expect(model.lines[0].text == "a = 10")
        // While the number is being retyped the range is kept.
        model.setText("a = ", of: id)
        #expect(model.slider(of: id) == nil)
        model.setText("a = 1", of: id)
        #expect(model.slider(of: id) == SliderRange(minimum: 0, maximum: 40, step: 5))
    }

    @Test func narrowingTheRangeMovesTheValueInside() {
        let model = model("a = 8")
        model.setSliderMaximum(5, of: model.lines[0].id)
        #expect(model.lines[0].text == "a = 5")
        #expect(model.slider(of: model.lines[0].id)?.maximum == 5)
    }

    @Test func endsOfASliderAreRead() {
        let model = model("a = 1")
        #expect(model.number(from: "-5") == -5)
        #expect(model.number(from: "2pi") == 2 * .pi)
        #expect(model.number(from: "2,5") == 2.5)
        for text in ["", "a", "1/0", "x", "(1, 2)"] { #expect(model.number(from: text) == nil) }
    }

    @Test func playing() {
        let model = model("a = 9", "a")
        let id = model.lines[0].id
        model.setSliderMinimum(0, of: id)
        model.togglePlaying(id)
        #expect(model.isPlaying(id) && model.isPlaying)
        model.advancePlaying(by: SliderRun.seconds * 0.05)
        #expect(model.answer(of: model.lines[1].id) == "9.5")
        model.advancePlaying(by: SliderRun.seconds * 0.1)
        #expect(model.answer(of: model.lines[1].id) == "9.5")
        // Typing in the line ends it.
        model.setText("a = 3", of: id)
        #expect(!model.isPlaying)
        model.togglePlaying(id)
        model.stopPlaying()
        #expect(!model.isPlaying(id))
        model.togglePlaying(id)
        model.slide(id, to: 1)
        #expect(!model.isPlaying)
        model.togglePlaying(id)
        model.delete(id)
        #expect(!model.isPlaying)
    }

    // MARK: Points of interest

    @Test func pointsFollowTheLines() async {
        let model = model("y = x^2 - a", "a = 4")
        await model.pointsAreFound()
        #expect(Set(model.dots.map(\.point.x)) == [-2, 0, 2])
        #expect(model.dots.allSatisfy { $0.lines == [model.lines[0].id] })
        model.slide(model.lines[1].id, to: 1)
        await model.pointsAreFound()
        #expect(Set(model.dots.map(\.point.x)) == [-1, 0, 1])
        model.toggleHidden(model.lines[0].id)
        await model.pointsAreFound()
        #expect(model.dots.isEmpty)
    }

    @Test func dotsOfMissingLinesDisappearAtOnce() async {
        let model = model("y = x^2 - 4", "y = x")
        await model.pointsAreFound()
        model.setText("y = x^", of: model.lines[0].id)
        #expect(model.dots.allSatisfy { $0.lines == [model.lines[1].id] })
    }

    @Test func pointsFollowTheView() async {
        let model = model("sin(x)")
        await model.pointsAreFound()
        #expect(!model.dots.contains { $0.point.x > 10 })
        model.viewport.pan(by: CGSize(width: -400, height: 0))
        await model.pointsAreFound()
        #expect(model.dots.contains { $0.point.x > 12 })
    }

    @Test func labelsAreShownAndHidden() async {
        let model = model("y = x^2 - a", "a = 4")
        await model.pointsAreFound()
        let root = model.dots.first { $0.point.x == 2 }!
        model.toggleLabel(root)
        #expect(model.labeledDots.map(\.point.x) == [2])
        // It stays on its root while that moves, and while it is out of view.
        model.slide(model.lines[1].id, to: 4.5)
        await model.pointsAreFound()
        #expect(model.labeledDots.count == 1 && abs(model.labeledDots[0].point.x - 4.5.squareRoot()) < 1e-9)
        model.viewport.pan(by: CGSize(width: 800, height: 0))
        await model.pointsAreFound()
        #expect(model.labeledDots.isEmpty)
        model.viewport = .home
        await model.pointsAreFound()
        #expect(model.labeledDots.count == 1)
        model.toggleLabel(model.labeledDots[0])
        #expect(model.labeledDots.isEmpty)
    }

    @Test func plottedPointsCanBeLabeled() async {
        let model = model("(a, 2a)", "a = 1")
        let point = model.plottedPoints[0]
        #expect(point.point == GraphPoint(x: 1, y: 2))
        model.toggleLabel(point)
        model.slide(model.lines[1].id, to: 3)
        #expect(model.labeledDots.map(\.point) == [GraphPoint(x: 3, y: 6)])
        #expect(model.text(of: GraphPoint(x: 3, y: 6)) == "(3, 6)")
    }

    @Test func tracing() {
        let model = model("y = x^2", "1/x")
        model.trace = GraphTrace(line: model.lines[0].id, x: 3)
        #expect(model.tracedPoint == GraphPoint(x: 3, y: 9))
        model.trace = GraphTrace(line: model.lines[1].id, x: 0)
        #expect(model.tracedPoint == nil)
        model.delete(model.lines[1].id)
        #expect(model.trace == nil)
    }

    @Test func theGraphDescribesItself() async {
        let model = model("y = x^2 - 4", "(1, 2)")
        await model.pointsAreFound()
        let text = model.graphDescription
        #expect(text.contains("y = x^2 - 4: root (-2, 0), root (2, 0), y-intercept and lowest point (0, -4)"))
        #expect(text.contains("Point (1, 2)"))
        for line in model.lines { model.setText("", of: line.id) }
        #expect(model.graphDescription == "Graph, empty")
    }

    // MARK: View

    @Test func zoomButtons() {
        let model = model("x")
        model.zoom(by: 2, axes: .both)
        #expect(model.viewport.unitsPerPointX == 0.0125 && model.viewport.center == GraphPoint(x: 0, y: 0))
        model.showHome()
        #expect(model.viewport == .home)
    }

    // MARK: Storage

    @Test func everythingIsKept() {
        let storage = MemoryCalculatorStorage()
        let first = model("y = a x", "a = 3", storage: storage)
        first.setSliderMaximum(20, of: first.lines[1].id)
        first.toggleHidden(first.lines[0].id)
        first.setColor(4, of: first.lines[0].id)
        first.viewport.pan(by: CGSize(width: 10, height: 0))
        first.listWidth = 400
        first.isListShown = false
        first.isKeypadShown = true
        first.save()
        let second = CalculatorModel(storage: storage)
        #expect(second.lines == first.lines)
        #expect(second.viewport == first.viewport)
        #expect(second.listWidth == 400 && !second.isListShown && second.isKeypadShown)
        #expect(second.curves.isEmpty)
    }

    @Test func changesAreSavedWithoutBeingAsked() async throws {
        let storage = MemoryCalculatorStorage()
        let model = CalculatorModel(storage: storage, saveDelay: .milliseconds(5))
        model.setText("42", of: model.lines[3].id)
        for _ in 0..<200 where storage.data == nil { try await Task.sleep(for: .milliseconds(5)) }
        #expect(CalculatorModel(storage: storage).lines[3].text == "42")
    }

    @Test func damagedStorageGivesTheStart() throws {
        for data in [Data(), Data("{".utf8), Data("[1]".utf8), Data(#"{"lines":[]}"#.utf8), Data(#"{"lines":5}"#.utf8)] {
            let storage = MemoryCalculatorStorage()
            storage.data = data
            #expect(CalculatorModel(storage: storage).lines.map(\.text) == CalculatorState.start.lines.map(\.text))
        }
    }

    @Test func damagedPartsAreRepaired() throws {
        let storage = MemoryCalculatorStorage()
        storage.data = Data(#"""
        {"lines":[{"id":"6B1D1E0E-6E0E-4B0B-9E0E-0123456789AB","text":"a = 1","isHidden":false,"color":99,"slider":{"minimum":5,"maximum":1,"step":0}},
                  {"id":"6B1D1E0E-6E0E-4B0B-9E0E-0123456789AB","text":"a","isHidden":false}],
         "viewport":{"center":{"x":0,"y":0},"unitsPerPointX":0,"unitsPerPointY":1},"listWidth":-4,"isListShown":true,"isKeypadShown":false}
        """#.utf8)
        let model = CalculatorModel(storage: storage)
        #expect(model.lines.map(\.text) == ["a = 1", "a"])
        #expect(model.lines[0].id != model.lines[1].id)
        #expect(model.viewport == .home)
        #expect(model.listWidth == CalculatorState.start.listWidth)
        #expect(model.slider(of: model.lines[0].id) == SliderRange())
        #expect(model.lines[0].color.map { $0 < CalculatorLine.colorCount } != false)
    }

    @Test func defaultsStorage() throws {
        let name = "calculator-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let storage = DefaultsCalculatorStorage(defaults: defaults)
        #expect(storage.load() == nil)
        storage.save(Data("x".utf8))
        #expect(storage.load() == Data("x".utf8))
        #expect(defaults.data(forKey: "calculator.state") != nil)
    }

    @Test func settings() throws {
        let name = "calculator-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        #expect(CalculatorSettings(defaults: defaults) == CalculatorSettings(angle: .radians, decimals: 6))
        defaults.set("degrees", forKey: CalculatorSettings.angleKey)
        defaults.set(99, forKey: CalculatorSettings.decimalsKey)
        #expect(CalculatorSettings(defaults: defaults) == CalculatorSettings(angle: .degrees, decimals: 12))
        defaults.set("nonsense", forKey: CalculatorSettings.angleKey)
        #expect(CalculatorSettings(defaults: defaults).angle == .radians)
    }
}
