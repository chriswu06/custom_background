import Foundation

public struct GraphPoint: Equatable, Codable, Sendable {
    public var x: Double
    public var y: Double

    public init(x: Double, y: Double) {
        self.x = x
        self.y = y
    }
}

/// What one line turned out to be.
public enum LineResult: Equatable, Sendable {
    case empty
    case answer(Double)
    /// `isLiteral` if a plain number follows the `=`, so that a slider can write another.
    case variable(Double, isLiteral: Bool)
    case curve(MathProgram)
    case point(GraphPoint)
    case error(MathError)

    public static func == (a: LineResult, b: LineResult) -> Bool {
        switch (a, b) {
        case (.empty, .empty): true
        case (.answer(let a), .answer(let b)): a.bitPattern == b.bitPattern
        case (.variable(let a, let c), .variable(let b, let d)): a.bitPattern == b.bitPattern && c == d
        case (.curve(let a), .curve(let b)): a === b
        case (.point(let a), .point(let b)): a == b
        case (.error(let a), .error(let b)): a == b
        default: false
        }
    }
}

/// Calculates all lines together. Any line may use what any other defines.
public struct Worksheet: Sendable {
    /// Reading a line gives the same as long as the same names are defined, so a slider that moves only
    /// has one line to read.
    private var read: [String: Result<MathParser.Body, MathError>] = [:]
    private var readNames = MathNames()

    public init() {}

    public mutating func solve(_ texts: [String], angle: AngleUnit) -> [LineResult] {
        let heads = texts.map(LineHead.init)
        let names = Self.names(heads)
        if names != readNames { read = [:] }
        readNames = names

        let seen = read
        let lines = heads.map { head in line(head, names: names) }
        read = read.filter { key, _ in seen[key] == nil || lines.contains { $0.key == key } }
        return Solver(lines: lines, angle: angle).results()
    }

    private static func names(_ heads: [LineHead]) -> MathNames {
        var names = MathNames()
        for head in heads {
            switch head.kind {
            case .variable(let name): names.variables.insert(name)
            case .function(let name, _): names.functions.insert(name)
            default: break
            }
        }
        // The lines themselves say that these are defined twice.
        names.functions.subtract(names.variables)
        return names
    }

    private mutating func line(_ head: LineHead, names: MathNames) -> SheetLine {
        guard case .failure(let error) = head.status else {
            guard !head.body.isEmpty else { return SheetLine(head: head, key: "", body: nil) }
            // The parameter decides how the rest is read.
            let key = (head.parameter ?? "") + "\n" + head.body
            let result = read[key] ?? Result { () throws(MathError) in
                try MathParser.parse(head.body, names: head.parameter.map(names.with(parameter:)) ?? names)
            }
            read[key] = result
            return SheetLine(head: head, key: key, body: result)
        }
        return SheetLine(head: head, key: "", body: .failure(error))
    }
}

/// The part before the `=`.
struct LineHead {
    enum Kind: Equatable {
        case expression
        /// `y = …`
        case curve
        case variable(String)
        case function(String, parameter: String)
    }

    var kind = Kind.expression
    var body: String
    var status: Result<Void, MathError> = .success(())

    /// The letter the line is a function of.
    var parameter: String? { if case .function(_, let parameter) = kind { parameter } else { nil } }

    init(_ text: String) {
        let parts = text.split(separator: "=", omittingEmptySubsequences: false)
        body = parts.last!.trimmingCharacters(in: .whitespaces)
        guard parts.count > 1 else { return }
        let left = parts[0].trimmingCharacters(in: .whitespaces)
        do throws(MathError) {
            guard parts.count == 2 else { throw MathError("A line can have only one =.") }
            if body.isEmpty, Self.isCalculation(left) {
                body = left
                return
            }
            kind = try Self.kind(left)
            if body.isEmpty { throw MathError("Something is missing after =.") }
        } catch {
            status = .failure(error)
        }
    }

    /// `2+3 =`, as typed into a pocket calculator, only asks for the answer.
    private static func isCalculation(_ left: String) -> Bool {
        guard let first = left.first, (try? kind(left)) == nil else { return false }
        return !first.isLetter || left.contains { !$0.isNamePart && !$0.isASCIIDigit && $0 != "_" }
    }

    private static func kind(_ left: String) throws(MathError) -> Kind {
        let noName = MathError("Write a name before =, as in a = 2.")
        let name = String(left.prefix { $0 != "(" }).trimmingCharacters(in: .whitespaces)
        guard let first = name.first, first.isLetter else { throw noName }
        let letters = name.prefix(while: \.isLetter)
        let rest = name.dropFirst(letters.count)
        if !rest.isEmpty, rest.allSatisfy(\.isASCIIDigit) {
            throw MathError("A number in a name goes after _, as in \(letters)_\(rest).")
        }
        try checkNotBuiltIn(name)
        guard isName(name) else { throw noName }
        let argument = left.dropFirst(left.prefix { $0 != "(" }.count).trimmingCharacters(in: .whitespaces)
        guard !argument.isEmpty else {
            if name == "x" { throw MathError("x is the graph's own letter. Use another name.") }
            return name == "y" ? .curve : .variable(name)
        }
        if name == "x" { throw MathError("x is the graph's own letter. Use another name.") }
        guard argument.hasSuffix(")") else { throw MathError("Missing )") }
        let parameter = argument.dropFirst().dropLast().trimmingCharacters(in: .whitespaces)
        if parameter.contains(",") { throw MathError("A function can have only one letter in its brackets.") }
        try checkNotBuiltIn(parameter)
        guard isName(parameter) else { throw MathError("Write one letter in the brackets, as in \(name)(x) = x^2.") }
        return name == "y" && parameter == "x" ? .curve : .function(name, parameter: parameter)
    }

    private static func checkNotBuiltIn(_ name: String) throws(MathError) {
        if MathNames.isBuiltIn(name) { throw MathError("\(name) is built in. Use another name.") }
    }

    /// Letters, with a subscript if wanted: `a`, `rate`, `x_1`.
    private static func isName(_ name: String) -> Bool {
        let parts = name.split(separator: "_", omittingEmptySubsequences: false)
        guard let letters = parts.first, !letters.isEmpty, letters.allSatisfy(\.isNamePart), parts.count <= 2 else { return false }
        guard parts.count == 2 else { return true }
        // The tokenizer reads a subscript either as digits or as letters followed by anything.
        guard let first = parts[1].first else { return false }
        return first.isASCIIDigit ? parts[1].allSatisfy(\.isASCIIDigit)
            : parts[1].allSatisfy { $0.isNamePart || $0.isASCIIDigit }
    }
}

/// A line that has been read.
struct SheetLine {
    let head: LineHead
    let key: String
    /// Nil for an empty line.
    let body: Result<MathParser.Body, MathError>?

    var expressions: [MathExpression] {
        switch body {
        case .success(.expression(let expression)): [expression]
        case .success(.point(let x, let y)): [x, y]
        default: []
        }
    }

    /// The name this line gives a value.
    var definedName: String? {
        switch head.kind {
        case .variable(let name), .function(let name, _): name
        case .expression, .curve: nil
        }
    }

    /// Names that other lines have to define, in order and without repeats.
    var usedNames: [String] {
        var names: [String] = []
        for expression in expressions {
            expression.forEach { part in
                switch part {
                case .name(let name) where name != head.parameter, .call(let name, _):
                    if !names.contains(name) { names.append(name) }
                default: break
                }
            }
        }
        return names
    }

    var usesX: Bool { head.parameter != "x" && usedNames.contains("x") }

    var usesAns: Bool {
        var found = false
        expressions.forEach { $0.forEach { if $0 == .ans { found = true } } }
        return found
    }

    /// Whether a number stands at the end of this line, for `ans`. A broken line would show one too.
    var showsAnswer: Bool {
        guard let body else { return false }
        switch (head.kind, body) {
        case (.expression, .success(.expression)): return !usesX
        case (.expression, .failure): return true
        case (.variable, .success(.expression(let expression))): return !expression.isLiteral
        default: return false
        }
    }
}

extension MathExpression {
    var isLiteral: Bool {
        switch self {
        case .number: true
        case .negate(.number): true
        default: false
        }
    }
}

/// Calculates the lines in the order they need each other.
private struct Solver {
    let lines: [SheetLine]
    /// The lines that define each name.
    let definitions: [String: [Int]]
    private var compiler: MathCompiler
    private var found: [LineResult?]

    init(lines: [SheetLine], angle: AngleUnit) {
        self.lines = lines
        definitions = Dictionary(grouping: lines.indices.filter { lines[$0].definedName != nil }) { lines[$0].definedName! }
        compiler = MathCompiler(angle: angle)
        found = Array(repeating: nil, count: lines.count)
    }

    func results() -> [LineResult] {
        var solver = self
        for group in DependencyOrder.groups(of: lines.indices.map { needs(lines[$0], at: $0) }) {
            if group.isCircle {
                for index in group.members { solver.found[index] = .error(circle(group.members)) }
            } else {
                for index in group.members { solver.solve(index) }
            }
        }
        return solver.found.map { $0 ?? .empty }
    }

    /// The lines that have to be calculated before this one.
    private func needs(_ line: SheetLine, at index: Int) -> [Int] {
        var needed = line.usedNames.flatMap { definitions[$0] ?? [] }
        if line.usesAns, let above = answer(above: index) { needed.append(above) }
        return needed
    }

    private func answer(above index: Int) -> Int? { lines[..<index].lastIndex(where: \.showsAnswer) }

    private func circle(_ members: [Int]) -> MathError {
        let names = members.sorted().compactMap { lines[$0].definedName }
        switch names.count {
        case 0: return MathError("These lines use each other, in a circle.")
        case 1: return MathError("\(names[0]) is defined by itself.")
        default: return MathError("\(list(names)) are defined by each other, in a circle.")
        }
    }

    private mutating func solve(_ index: Int) {
        do {
            found[index] = try result(of: index)
        } catch {
            found[index] = .error(error)
        }
    }

    private mutating func result(of index: Int) throws(MathError) -> LineResult {
        let line = lines[index]
        if let name = line.definedName, definitions[name]!.count > 1 { throw Self.definedTwice(name) }
        guard let body = line.body else { return .empty }
        let content = try body.get()
        try checkNames(line)
        compiler.ans = try ans(for: line, at: index)

        switch (line.head.kind, content) {
        case (.expression, .point(let x, let y)):
            if line.usesX { throw MathError("A point can't use x.") }
            return .point(GraphPoint(x: try number(x), y: try number(y)))
        case (_, .point):
            throw MathError("A point has to be alone on its line.")
        case (.expression, .expression(let expression)) where !line.usesX:
            return .answer(try number(expression))
        case (.expression, .expression(let expression)), (.curve, .expression(let expression)):
            return .curve(try compiler.program(for: expression, argument: "x"))
        case (.variable(let name), .expression(let expression)):
            if line.usesX { throw MathError("To use x, write \(name)(x) = …") }
            let value = try number(expression)
            compiler.values[name] = value
            return .variable(value, isLiteral: expression.isLiteral)
        case (.function(let name, let parameter), .expression(let expression)):
            if line.usesX { throw MathError("\(name) uses \(parameter), so x has no value here.") }
            let program = try compiler.program(for: expression, argument: parameter)
            compiler.functions[name] = program
            return .curve(program)
        }
    }

    private func number(_ expression: MathExpression) throws(MathError) -> Double {
        try compiler.program(for: expression, argument: "").value(at: 0)
    }

    private func ans(for line: SheetLine, at index: Int) throws(MathError) -> Double? {
        guard line.usesAns else { return nil }
        guard let above = answer(above: index) else { throw MathError("There is no answer above.") }
        switch found[above] {
        case .answer(let value), .variable(let value, _): return value
        default: throw MathError("The line above has no answer.")
        }
    }

    /// Throws unless every name the line uses has a value.
    private func checkNames(_ line: SheetLine) throws(MathError) {
        let used = line.usedNames.filter { $0 != "x" }
        if used.contains("y") { throw MathError("y can only be at the start, as in y = x^2.") }
        let missing = used.filter { definitions[$0] == nil }
        if missing.count == 1 {
            let name = missing[0]
            let hint = line.calls(name) ? "Add a line such as \(name)(x) = x^2 or \(name) = 1." : "Add a line \(name) = 1."
            throw MathError("\(name) is not defined. \(hint)", undefined: missing)
        }
        if missing.count > 1 {
            throw MathError("\(list(missing)) are not defined. Add a line for each, such as \(missing[0]) = 1.", undefined: missing)
        }
        for name in used {
            let lines = definitions[name]!
            if lines.count > 1 { throw Self.definedTwice(name) }
            if case .error = found[lines[0]] { throw MathError("\(name) has no value. See its line.") }
        }
    }

    private static func definedTwice(_ name: String) -> MathError { MathError("\(name) is defined on more than one line.") }

    private func list(_ names: [String]) -> String {
        names.dropLast().joined(separator: ", ") + " and " + names.last!
    }
}

private extension SheetLine {
    /// Whether `name` stands in front of a bracket, as a function would.
    func calls(_ name: String) -> Bool {
        let compact = head.body.filter { !$0.isWhitespace }
        return compact.contains(name + "(")
    }
}

/// Groups of lines that need each other, each after the ones it needs (Tarjan's algorithm).
private struct DependencyOrder {
    struct Group {
        var members: [Int]
        var isCircle: Bool
    }

    private let needs: [[Int]]
    private var order: [Int?]
    private var lowest: [Int]
    private var isOnStack: [Bool]
    private var stack: [Int] = []
    private var groups: [Group] = []
    private var counter = 0

    static func groups(of needs: [[Int]]) -> [Group] {
        var search = DependencyOrder(needs: needs)
        for index in needs.indices where search.order[index] == nil { search.visit(index) }
        return search.groups
    }

    private init(needs: [[Int]]) {
        self.needs = needs
        order = Array(repeating: nil, count: needs.count)
        lowest = Array(repeating: 0, count: needs.count)
        isOnStack = Array(repeating: false, count: needs.count)
    }

    private mutating func visit(_ index: Int) {
        order[index] = counter
        lowest[index] = counter
        counter += 1
        stack.append(index)
        isOnStack[index] = true
        for next in needs[index] {
            if order[next] == nil {
                visit(next)
                lowest[index] = min(lowest[index], lowest[next])
            } else if isOnStack[next] {
                lowest[index] = min(lowest[index], order[next]!)
            }
        }
        guard lowest[index] == order[index] else { return }
        let members = Array(stack[stack.lastIndex(of: index)!...])
        stack.removeLast(members.count)
        for member in members { isOnStack[member] = false }
        groups.append(Group(members: members, isCircle: members.count > 1 || needs[index].contains(index)))
    }
}
