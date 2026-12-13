import CoreGraphics
import Foundation
import Observation

public struct GraphCurve: Sendable {
    public let line: UUID
    public let color: Int
    public let program: MathProgram
}

/// A dot on the graph: a point of interest, or one the user wrote as a line (then without kinds).
public struct GraphDot: Equatable, Sendable {
    public var point: GraphPoint
    public var kinds: [InterestPoint.Kind]
    public var lines: [UUID]
    public var color: Int

    public init(point: GraphPoint, kinds: [InterestPoint.Kind], lines: [UUID], color: Int) {
        (self.point, self.kinds, self.lines, self.color) = (point, kinds, lines, color)
    }
}

/// The place on a curve that is being traced.
public struct GraphTrace: Equatable, Sendable {
    public var line: UUID
    public var x: Double

    public init(line: UUID, x: Double) {
        self.line = line
        self.x = x
    }
}

/// The calculator's lines, their results and the view of the graph. Saves itself.
@MainActor @Observable
public final class CalculatorModel {
    public private(set) var lines: [CalculatorLine]
    /// One for each line.
    private var results: [LineResult] = []

    public var angle: AngleUnit { didSet { if angle != oldValue { solve() } } }
    public var decimals: Int

    public var viewport: GraphViewport {
        didSet {
            guard viewport != oldValue else { return }
            findPoints(curvesChanged: false)
            scheduleSave()
        }
    }
    /// The graph's size on screen.
    public var graphSize = CGSize.zero {
        didSet { if graphSize != oldValue { findPoints(curvesChanged: false) } }
    }
    public var listWidth: Double { didSet { scheduleSave() } }
    public var isListShown: Bool { didSet { scheduleSave() } }
    public var isKeypadShown: Bool { didSet { scheduleSave() } }

    /// Points of interest in view.
    private var found: [GraphDot] = []
    private var labels: [GraphDot] = []
    public var trace: GraphTrace?

    private var deleted: [(line: CalculatorLine, index: Int)] = []
    private var runs: [UUID: SliderRun] = [:]

    @ObservationIgnored private var sheet = Worksheet()
    @ObservationIgnored private let storage: any CalculatorStorage
    @ObservationIgnored private let saveDelay: Duration
    @ObservationIgnored private var saving: Task<Void, Never>?
    @ObservationIgnored private var search: Task<Void, Never>?
    @ObservationIgnored private var searchID = 0
    @ObservationIgnored private var isSearching = false
    /// A curve changed since the last finished search.
    @ObservationIgnored private var curvesChanged = false

    public init(storage: any CalculatorStorage, settings: CalculatorSettings = .init(), saveDelay: Duration = .seconds(1)) {
        self.storage = storage
        self.saveDelay = saveDelay
        let state = CalculatorState(reading: storage.load())
        lines = state.lines
        viewport = state.viewport
        listWidth = state.listWidth
        isListShown = state.isListShown
        isKeypadShown = state.isKeypadShown
        angle = settings.angle
        decimals = settings.decimals
        solve()
    }

    // MARK: Results

    private func index(of id: UUID) -> Int? { lines.firstIndex { $0.id == id } }

    public func result(of id: UUID) -> LineResult? { index(of: id).map { results[$0] } }

    /// The text at the end of a line.
    public func answer(of id: UUID) -> String? {
        switch result(of: id) {
        case .answer(let value), .variable(let value, isLiteral: false): NumberText.string(value, decimals: decimals)
        case .point(let point):
            [point.x, point.y].first { !$0.isFinite }.map { NumberText.string($0, decimals: decimals) }
        default: nil
        }
    }

    /// What is wrong with a line.
    public func message(of id: UUID) -> String? {
        if case .error(let error) = result(of: id) { error.message } else { nil }
    }

    /// Names a line needs that no line defines and that could be sliders.
    public func missingNames(of id: UUID) -> [String] {
        if case .error(let error) = result(of: id) { error.undefined } else { [] }
    }

    /// The names the lines define, for the keypad: functions with an open bracket.
    public var definedNames: [String] {
        lines.map { LineHead($0.text) }.reduce(into: []) { names, head in
            let name: String
            switch head.kind {
            case .variable(let variable): name = variable
            case .function(let function, _): name = function + "("
            case .expression, .curve: return
            }
            if !names.contains(name) { names.append(name) }
        }
    }

    private func solve() {
        results = sheet.solve(lines.map(\.text), angle: angle)
        for (index, result) in results.enumerated() {
            switch result {
            case .curve, .point: if lines[index].color == nil { lines[index].color = freeColor }
            case .variable(let value, isLiteral: true):
                lines[index].slider = (lines[index].slider ?? SliderRange()).including(value)
            default: break
            }
        }
        if let traced = trace?.line, !curves.contains(where: { $0.line == traced }) { trace = nil }
        findPoints(curvesChanged: true)
        scheduleSave()
    }

    /// The first of the colors used least.
    private var freeColor: Int {
        var uses = Array(repeating: 0, count: CalculatorLine.colorCount)
        for line in lines { if let color = line.color { uses[color] += 1 } }
        return uses.firstIndex(of: uses.min()!)!
    }

    // MARK: Editing

    public func setText(_ text: String, of id: UUID) {
        guard let index = index(of: id), lines[index].text != text else { return }
        runs[id] = nil
        lines[index].text = text
        solve()
    }

    /// Adds an empty line and returns it.
    @discardableResult
    public func insertLine(after id: UUID?) -> UUID {
        insert("", at: id.flatMap(index).map { $0 + 1 } ?? lines.count)
    }

    private func insert(_ text: String, at index: Int) -> UUID {
        let line = CalculatorLine(text: text)
        lines.insert(line, at: index)
        solve()
        return line.id
    }

    /// Starts a line with what was typed while no line had the keyboard. The last line is used if it is empty.
    public func startLine(with text: String) -> UUID {
        guard let last = lines.last, last.text.isEmpty else { return insert(text, at: lines.count) }
        setText(text, of: last.id)
        return last.id
    }

    /// The line `offset` places below.
    public func line(_ offset: Int, from id: UUID) -> UUID? {
        guard let index = index(of: id), lines.indices.contains(index + offset) else { return nil }
        return lines[index + offset].id
    }

    /// Backspace in an empty line. Returns the line to go on in, or nil if nothing was removed.
    public func removeIfEmpty(_ id: UUID) -> UUID? {
        guard let index = index(of: id), lines[index].text.isEmpty, lines.count > 1 else { return nil }
        let next = line(-1, from: id) ?? line(1, from: id)
        delete(id)
        return next
    }

    public func delete(_ id: UUID) {
        guard let index = index(of: id) else { return }
        let line = lines.remove(at: index)
        runs[id] = nil
        if !line.text.isEmpty { deleted.append((line, index)) }
        if lines.isEmpty { lines = [CalculatorLine()] }
        solve()
    }

    public var lastDeleted: CalculatorLine? { deleted.last?.line }

    public func undoDelete() {
        guard let (line, index) = deleted.popLast() else { return }
        if lines.count == 1, lines[0].text.isEmpty { lines = [] }
        lines.insert(line, at: min(index, lines.count))
        solve()
    }

    /// Adds `c = 1` below a line that needs c.
    public func defineMissing(for id: UUID) {
        guard let index = index(of: id) else { return }
        let added = missingNames(of: id).map { CalculatorLine(text: "\($0) = 1") }
        guard !added.isEmpty else { return }
        lines.insert(contentsOf: added, at: index + 1)
        solve()
    }

    public func toggleHidden(_ id: UUID) {
        guard let index = index(of: id) else { return }
        lines[index].isHidden.toggle()
        findPoints(curvesChanged: true)
        scheduleSave()
    }

    public func setColor(_ color: Int, of id: UUID) {
        guard let index = index(of: id), (0..<CalculatorLine.colorCount).contains(color) else { return }
        lines[index].color = color
        scheduleSave()
    }

    // MARK: Sliders

    /// The range of the slider below a line such as `a = 2`.
    public func slider(of id: UUID) -> SliderRange? { sliderValue(of: id) == nil ? nil : index(of: id).flatMap { lines[$0].slider } }

    public func sliderValue(of id: UUID) -> Double? {
        if case .variable(let value, isLiteral: true) = result(of: id), value.isFinite { value } else { nil }
    }

    /// The user drags the slider.
    public func slide(_ id: UUID, to value: Double) {
        runs[id] = nil
        guard let range = slider(of: id) else { return }
        write([id: range.snapped(value)])
    }

    private func write(_ values: [UUID: Double]) {
        var isChanged = false
        for (id, value) in values where value != sliderValue(of: id) {
            guard let index = index(of: id) else { continue }
            lines[index].text = SliderRange.rewrite(lines[index].text, to: value)
            isChanged = true
        }
        if isChanged { solve() }
    }

    public func setSliderMinimum(_ value: Double, of id: UUID) { edit(id) { $0.setMinimum(value) } }
    public func setSliderMaximum(_ value: Double, of id: UUID) { edit(id) { $0.setMaximum(value) } }
    public func setSliderStep(_ value: Double, of id: UUID) { edit(id) { $0.setStep(value) } }

    /// What was typed as an end or step of a slider, which may be `2pi`.
    public func number(from text: String) -> Double? {
        var sheet = Worksheet()
        guard case .answer(let value) = sheet.solve([text], angle: angle)[0], value.isFinite else { return nil }
        return value
    }

    private func edit(_ id: UUID, _ change: (inout SliderRange) -> Void) {
        guard let index = index(of: id), var range = slider(of: id), let value = sliderValue(of: id) else { return }
        change(&range)
        guard range != lines[index].slider else { return }
        lines[index].slider = range
        if runs[id] != nil { runs[id] = SliderRun(value: min(max(value, range.minimum), range.maximum), range: range) }
        // Otherwise the value would widen the range again.
        if value < range.minimum || value > range.maximum { write([id: range.snapped(value)]) }
        scheduleSave()
    }

    // MARK: Playing

    public var isPlaying: Bool { !runs.isEmpty }
    public func isPlaying(_ id: UUID) -> Bool { runs[id] != nil }

    public func togglePlaying(_ id: UUID) {
        if runs[id] != nil {
            runs[id] = nil
        } else if let range = slider(of: id), let value = sliderValue(of: id) {
            runs[id] = SliderRun(value: value, range: range)
        }
    }

    public func stopPlaying() { runs = [:] }

    /// Moves every playing slider on by this time.
    public func advancePlaying(by seconds: Double) {
        var values: [UUID: Double] = [:]
        for id in runs.keys {
            runs[id]!.advance(by: seconds)
            values[id] = runs[id]!.range.snapped(runs[id]!.value)
        }
        write(values)
    }

    // MARK: Graph

    public var curves: [GraphCurve] {
        zip(lines, results).compactMap { line, result in
            guard !line.isHidden, case .curve(let program) = result else { return nil }
            return GraphCurve(line: line.id, color: line.color ?? 0, program: program)
        }
    }

    /// The points that are lines of their own.
    public var plottedPoints: [GraphDot] {
        zip(lines, results).compactMap { line, result in
            guard !line.isHidden, case .point(let point) = result, point.x.isFinite, point.y.isFinite else { return nil }
            return GraphDot(point: point, kinds: [], lines: [line.id], color: line.color ?? 0)
        }
    }

    /// Points of interest in view.
    public var dots: [GraphDot] {
        let colors = Dictionary(uniqueKeysWithValues: curves.map { ($0.line, $0.color) })
        return found.compactMap { dot in
            guard dot.lines.allSatisfy({ colors[$0] != nil }) else { return nil }
            var dot = dot
            dot.color = colors[dot.lines[0]]!
            return dot
        }
    }

    /// The dots whose coordinates are shown.
    public var labeledDots: [GraphDot] {
        guard !labels.isEmpty else { return [] }
        return (dots + plottedPoints).filter { dot in labels.contains { isSame($0, dot) } }
    }

    private func isSame(_ label: GraphDot, _ dot: GraphDot) -> Bool {
        guard label.lines == dot.lines else { return false }
        return dot.kinds.isEmpty || (label.point == dot.point && label.kinds == dot.kinds)
    }

    public func toggleLabel(_ dot: GraphDot) {
        if let index = labels.firstIndex(where: { isSame($0, dot) }) { labels.remove(at: index) } else { labels.append(dot) }
    }

    /// Where the traced curve is. Nil where it is undefined.
    public var tracedPoint: GraphPoint? {
        guard let trace, let curve = curves.first(where: { $0.line == trace.line }) else { return nil }
        let y = curve.program.value(at: trace.x)
        return y.isFinite ? GraphPoint(x: trace.x, y: y) : nil
    }

    public func text(of point: GraphPoint) -> String {
        NumberText.point(point, decimals: decimals, xSpan: max(graphSize.width, 1) * viewport.unitsPerPointX,
                         ySpan: max(graphSize.height, 1) * viewport.unitsPerPointY)
    }

    public func zoom(by factor: Double, axes: GraphViewport.Axes) {
        viewport.zoom(by: factor, axes: axes, around: CGPoint(x: graphSize.width / 2, y: graphSize.height / 2), in: graphSize)
    }

    public func showHome() { viewport = .home }

    /// For VoiceOver.
    public var graphDescription: String {
        let (curves, dots, points) = (curves, dots, plottedPoints)
        guard !curves.isEmpty || !points.isEmpty else { return "Graph, empty" }
        var parts = curves.map { curve in
            let text = lines[index(of: curve.line)!].text
            let own = dots.filter { $0.lines.first == curve.line }
                .map { dot in "\(dot.kinds.map(\.title).formatted(.list(type: .and).locale(Locale(identifier: "en_US")))) \(self.text(of: dot.point))" }
            return own.isEmpty ? text : "\(text): \(own.joined(separator: ", "))"
        }
        parts += points.map { "Point \(text(of: $0.point))" }
        return "Graph. " + parts.joined(separator: ". ")
    }

    // MARK: Finding points

    /// Looks for points of interest away from the main thread. A newer search replaces an older one.
    private func findPoints(curvesChanged: Bool) {
        // Searches that never finish would leave the dots where the curves no longer are.
        if curvesChanged, isSearching, self.curvesChanged { found = [] }
        if curvesChanged { self.curvesChanged = true }
        search?.cancel()
        searchID += 1
        let (id, curves) = (searchID, curves)
        guard !curves.isEmpty, graphSize.width > 0, graphSize.height > 0 else {
            isSearching = false
            show([])
            return
        }
        isSearching = true
        let finder = InterestFinder(xRange: viewport.xRange(in: graphSize), yRange: viewport.yRange(in: graphSize))
        search = Task.detached(priority: .userInitiated) { [weak self] in
            let points = finder.points(of: curves.map(\.program)) { Task.isCancelled }
            guard let points else { return }
            let dots = points.map { point in
                GraphDot(point: point.point, kinds: point.kinds, lines: point.curves.map { curves[$0].line },
                         color: curves[point.curves[0]].color)
            }
            await self?.finishSearch(id, dots)
        }
    }

    private func finishSearch(_ id: Int, _ dots: [GraphDot]) {
        guard id == searchID else { return }
        isSearching = false
        show(dots)
    }

    /// Labels stay with their points: after a curve changed, with the nearest one of the same kind.
    private func show(_ dots: [GraphDot]) {
        let reach = 80.0 // points on screen
        let viewport = viewport
        labels = labels.compactMap { label in
            guard !label.kinds.isEmpty, !dots.contains(label) else { return label }
            func distance(_ dot: GraphDot) -> Double {
                hypot((dot.point.x - label.point.x) / viewport.unitsPerPointX, (dot.point.y - label.point.y) / viewport.unitsPerPointY)
            }
            let nearest = dots.filter { $0.lines == label.lines && !Set($0.kinds).isDisjoint(with: label.kinds) }
                .min { distance($0) < distance($1) }
            if let nearest, distance(nearest) < (curvesChanged ? reach : 1) { return nearest }
            return curvesChanged ? nil : label
        }
        curvesChanged = false
        found = dots
    }

    /// Waits for the search that is running, for tests.
    func pointsAreFound() async {
        while isSearching { await search?.value }
    }

    // MARK: Saving

    private func scheduleSave() {
        guard saving == nil else { return }
        saving = Task { [weak self, saveDelay] in
            try? await Task.sleep(for: saveDelay)
            guard !Task.isCancelled else { return }
            self?.save()
        }
    }

    public func save() {
        saving?.cancel()
        saving = nil
        var state = CalculatorState(lines: lines)
        (state.viewport, state.listWidth) = (viewport, listWidth)
        (state.isListShown, state.isKeypadShown) = (isListShown, isKeypadShown)
        if let data = try? JSONEncoder().encode(state) { storage.save(data) }
    }
}

extension InterestPoint.Kind {
    public var title: String {
        switch self {
        case .root: "root"
        case .yIntercept: "y-intercept"
        case .minimum: "lowest point"
        case .maximum: "highest point"
        case .intersection: "intersection"
        }
    }
}
