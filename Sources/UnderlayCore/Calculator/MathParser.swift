/// Reads one expression. From weakest to strongest: `+ −`, then `× ÷` and implied multiplication, then a
/// leading minus, then `^` (from the right), then `! %`.
struct MathParser {
    private let tokens: [MathToken]
    private var index = 0
    private var nesting = 0
    /// Open `|` since the last open bracket: decides whether a `|` closes or opens.
    private var bars = 0

    private static let maximumLength = 1000
    private static let maximumNesting = 100

    enum Body: Equatable, Sendable {
        case expression(MathExpression)
        case point(MathExpression, MathExpression)
    }

    static func parse(_ text: String, names: MathNames) throws(MathError) -> Body {
        guard text.count <= maximumLength else { throw MathError("This line is too long.") }
        var parser = MathParser(tokens: try MathTokenizer.tokens(of: text, names: names))
        return try parser.body()
    }

    private init(tokens: [MathToken]) { self.tokens = tokens }

    private var current: MathToken? { index < tokens.count ? tokens[index] : nil }
    private var previous: MathToken? { index > 0 ? tokens[index - 1] : nil }

    private mutating func take(_ token: MathToken) -> Bool {
        guard current == token else { return false }
        index += 1
        return true
    }

    private mutating func body() throws(MathError) -> Body {
        if let point = try point() { return point }
        let expression = try sum()
        switch current {
        case nil: return .expression(expression)
        case .close: throw MathError("Missing (")
        case .comma: throw MathError("Unexpected comma.")
        default: throw MathError("Something is missing before \(current!.sign).")
        }
    }

    /// The whole line in one pair of brackets with a comma in it.
    private mutating func point() throws(MathError) -> Body? {
        guard current == .open, let comma = topLevelComma() else { return nil }
        index = 1
        let x = try sum()
        guard index == comma else { throw unexpected() }
        index += 1
        let y = try sum()
        if current == .comma { throw MathError("A point has two numbers, as in (2, 3).") }
        guard take(.close) else { throw MathError("Missing )") }
        guard current == nil else { throw MathError("A point has to be alone on its line.") }
        return .point(x, y)
    }

    /// The comma directly inside the first bracket, unless that bracket ends before it.
    private func topLevelComma() -> Int? {
        var depth = 0
        for (index, token) in tokens.enumerated() {
            switch token {
            case .open: depth += 1
            case .close:
                depth -= 1
                if depth == 0 { return nil }
            case .comma where depth == 1: return index
            default: break
            }
        }
        return nil
    }

    private func unexpected() -> MathError {
        switch current {
        case nil: MathError("Missing )")
        case .close: MathError("Missing (")
        case .comma: MathError("Unexpected comma.")
        default: MathError("Something is missing before \(current!.sign).")
        }
    }

    // MARK: Levels

    private mutating func sum() throws(MathError) -> MathExpression {
        nesting += 1
        defer { nesting -= 1 }
        guard nesting < Self.maximumNesting else { throw MathError("There are too many brackets.") }
        var left = try product()
        while current == .plus || current == .minus {
            let isAddition = current == .plus
            index += 1
            let right = try product()
            if right.isPercent, !left.isPercent {
                left = .binary(isAddition ? .addPercent : .subtractPercent, left, right)
            } else {
                left = .binary(isAddition ? .add : .subtract, left, right)
            }
        }
        return left
    }

    private mutating func product() throws(MathError) -> MathExpression {
        var left = try signed()
        while let token = current {
            switch token {
            case .times, .of:
                index += 1
                left = .binary(.multiply, left, try signed())
            case .divide:
                index += 1
                left = .binary(.divide, left, try signed())
            default:
                guard startsValue(token) else { return left }
                try checkNeighbors()
                left = .binary(.multiply, left, try powers())
            }
        }
        return left
    }

    /// Two numbers next to each other are a slip, not a product.
    private func checkNeighbors() throws(MathError) {
        guard case .number(_, let right) = current else { return }
        if case .number(_, let left) = previous { throw MathError("There is no sign between \(left) and \(right).") }
        if previous == .percent, index >= 2, case .number(_, let left) = tokens[index - 2] {
            throw MathError("For the remainder write mod(\(left), \(right)). For a share write \(left)% of \(right).")
        }
    }

    private func startsValue(_ token: MathToken) -> Bool {
        switch token {
        case .number, .constant, .name, .function, .userFunction, .ans, .open, .root: true
        case .bar: bars == 0
        default: false
        }
    }

    private mutating func signed() throws(MathError) -> MathExpression {
        nesting += 1
        defer { nesting -= 1 }
        guard nesting < Self.maximumNesting else { throw MathError("There are too many brackets.") }
        if take(.minus) { return .negate(try signed()) }
        if take(.plus) { return try signed() }
        return try powers()
    }

    private mutating func powers() throws(MathError) -> MathExpression {
        let base = try suffixed()
        guard take(.power) else { return base }
        return .binary(.power, base, try signed())
    }

    private mutating func suffixed() throws(MathError) -> MathExpression {
        var value = try atom()
        while true {
            if take(.factorial) {
                value = .factorial(value)
            } else if take(.percent) {
                value = .percent(value)
            } else {
                return value
            }
        }
    }

    private mutating func atom() throws(MathError) -> MathExpression {
        guard let token = current else { throw missing() }
        switch token {
        case .number(let value, _):
            index += 1
            return .number(value)
        case .constant(let value):
            index += 1
            return .constant(value)
        case .name(let name):
            index += 1
            return .name(name)
        case .ans:
            index += 1
            return .ans
        case .open:
            index += 1
            let arguments = try arguments()
            guard arguments.count == 1 else { throw MathError("A point has to be alone on its line.") }
            return arguments[0]
        case .bar:
            index += 1
            bars += 1
            let inner = try sum()
            guard take(.bar) else { throw current == nil || current == .close ? MathError("Missing |") : unexpected() }
            bars -= 1
            return .function(.abs, inner)
        case .root:
            index += 1
            return .function(.sqrt, take(.minus) ? .negate(try powers()) : try powers())
        case .function(let function):
            index += 1
            return try application(of: function)
        case .userFunction(let name):
            index += 1
            return try application(of: name)
        default:
            throw missing()
        }
    }

    /// Something was expected at the current place.
    private func missing() -> MathError {
        if current == .close, previous == .open { return MathError("There is nothing between ( and ).") }
        switch previous {
        case .plus, .minus, .times, .divide, .of, .power, .root: return MathError("Something is missing after \(previous!.sign).")
        case .bar: return MathError(current == nil ? "Missing |" : "There is nothing between | and |.")
        case .comma: return MathError("Something is missing after the comma.")
        case .open where current == nil: return MathError("Missing )")
        default: break
        }
        switch current {
        case .close: return MathError("Missing (")
        case .comma: return MathError("Something is missing before the comma.")
        case let token?: return MathError("Something is missing before \(token.sign).")
        case nil: return MathError("Something is missing.")
        }
    }

    // MARK: Functions

    /// The values up to the closing bracket; the open one is read already.
    private mutating func arguments() throws(MathError) -> [MathExpression] {
        let outerBars = bars
        bars = 0
        defer { bars = outerBars }
        var values = [try sum()]
        while take(.comma) { values.append(try sum()) }
        guard take(.close) else { throw current == nil || bars > 0 ? MathError("Missing )") : unexpected() }
        return values
    }

    /// The exponent in `sin^2(x)`: one number, name or bracket.
    private mutating func exponent() throws(MathError) -> MathExpression? {
        guard take(.power) else { return nil }
        if take(.minus) { return .negate(try simpleValue(after: .power)) }
        return try simpleValue(after: .power)
    }

    private mutating func simpleValue(after token: MathToken) throws(MathError) -> MathExpression {
        switch current {
        case .number, .constant, .name, .ans, .open: return try atom()
        default: throw MathError("Something is missing after \(token.sign).")
        }
    }

    private mutating func application(of function: MathFunction) throws(MathError) -> MathExpression {
        var base: MathExpression?
        if take(.base) {
            // log_(8) has only one of the two.
            let start = index
            base = try? simpleValue(after: .base)
            guard base != nil, !(tokens[start] == .open && current == nil) else {
                throw MathError("log needs a value, such as log_2(8).")
            }
        }
        var power = try exponent()
        var function = function
        if power == .negate(.number(1)) {
            guard let inverse = function.inverse else {
                throw MathError("\(function)^-1 can be read in two ways. Write 1/\(function)(…) instead.")
            }
            function = inverse
            power = nil
        }
        let value = try combine(function, base: base)
        return power.map { .binary(.power, value, $0) } ?? value
    }

    private mutating func combine(_ function: MathFunction, base: MathExpression?) throws(MathError) -> MathExpression {
        let values: [MathExpression]
        let hasBrackets = current == .open
        if take(.open) { values = try arguments() } else { values = [] }
        switch function {
        case .min, .max:
            guard hasBrackets else { throw MathError("\(function) needs brackets, such as \(function)(2, 3).") }
            let merge = function == .min ? MathOperator.minimum : .maximum
            return values.dropFirst().reduce(values[0]) { .binary(merge, $0, $1) }
        case .mod:
            guard values.count == 2 else { throw MathError("mod needs two values, such as mod(7, 3).") }
            return .binary(.modulo, values[0], values[1])
        case .log where values.count == 2 && base == nil:
            return .binary(.logarithm, values[0], values[1])
        default:
            guard values.count <= 1 else {
                throw MathError(function == .log ? "log takes a value and a base, such as log(8, 2)."
                    : "\(function) takes only one value.")
            }
            let argument: MathExpression
            if let value = values.first { argument = value } else { argument = try bareArgument(of: function, hasBase: base != nil) }
            return base.map { .binary(.logarithm, argument, $0) } ?? .function(function, argument)
        }
    }

    /// `sin 2x cos x` is sin(2x) · cos(x): without brackets everything multiplied without a sign belongs
    /// to the function, up to the next function.
    private mutating func bareArgument(of function: MathFunction, hasBase: Bool) throws(MathError) -> MathExpression {
        let isNegative = take(.minus)
        guard let token = current, startsValue(token) else {
            throw MathError("\(function) needs a value, such as \(hasBase ? "log_2(8)" : "\(function)(2)").")
        }
        var argument = try powers()
        while let token = current, startsValue(token) {
            if case .function = token { break }
            if case .userFunction = token { break }
            try checkNeighbors()
            argument = .binary(.multiply, argument, try powers())
        }
        return isNegative ? .negate(argument) : argument
    }

    private mutating func application(of name: String) throws(MathError) -> MathExpression {
        let power = try exponent()
        if power == .negate(.number(1)) {
            throw MathError("\(name)^-1 can be read in two ways. Write 1/\(name)(…) instead.")
        }
        guard take(.open) else { throw MathError("\(name) needs a value, such as \(name)(2).") }
        let values = try arguments()
        guard values.count == 1 else { throw MathError("\(name) takes only one value.") }
        let value = MathExpression.call(name, values[0])
        return power.map { .binary(.power, value, $0) } ?? value
    }
}

private extension MathExpression {
    var isPercent: Bool {
        switch self {
        case .percent: true
        case .negate(let inner): inner.isPercent
        default: false
        }
    }
}
