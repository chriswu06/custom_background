/// An expression of one argument, ready to be evaluated thousands of times: a list of steps that work on a
/// stack. Variables are numbers by now and everything constant is calculated already.
public final class MathProgram: Sendable {
    enum Step {
        case constant(Double)
        case argument
        case negate, percent, factorial
        case function(MathFunction)
        case binary(MathOperator)
        /// Numerator and denominator are on the stack above the base.
        case fractionalPower
        /// An index into `callees`.
        case call(Int)
    }

    private let steps: [Step]
    private let callees: [MathProgram]
    private let degrees: Bool
    private let stackSize: Int
    /// The steps of one evaluation, those of called functions included.
    let cost: Int

    fileprivate init(steps: [Step], callees: [MathProgram], degrees: Bool, stackSize: Int, cost: Int) {
        self.steps = steps
        self.callees = callees
        self.degrees = degrees
        self.stackSize = stackSize
        self.cost = cost
    }

    /// The value if it does not depend on the argument.
    var constant: Double? {
        if steps.count == 1, case .constant(let value) = steps[0] { value } else { nil }
    }

    /// Not a number where the line is undefined, infinite where it is too large.
    public func value(at x: Double) -> Double {
        if let constant { return constant }
        return withUnsafeTemporaryAllocation(of: Double.self, capacity: stackSize) { stack in
            var top = -1
            steps.withUnsafeBufferPointer { steps in
                for step in steps {
                    switch step {
                    case .constant(let value):
                        top += 1
                        stack[top] = value
                    case .argument:
                        top += 1
                        stack[top] = x
                    case .negate: stack[top] = -stack[top]
                    case .percent: stack[top] /= 100
                    case .factorial: stack[top] = UnderlayCore.factorial(stack[top])
                    case .function(let function): stack[top] = function.value(stack[top], degrees: degrees)
                    case .binary(let sign):
                        top -= 1
                        stack[top] = sign.value(stack[top], stack[top + 1])
                    case .fractionalPower:
                        top -= 2
                        stack[top] = power(stack[top], numerator: stack[top + 1], denominator: stack[top + 2])
                    case .call(let index): stack[top] = callees[index].value(at: stack[top])
                    }
                }
            }
            return stack[0]
        }
    }
}

/// Turns expressions into programs, given what the names in them stand for.
struct MathCompiler {
    var values: [String: Double] = [:]
    var functions: [String: MathProgram] = [:]
    var ans: Double?
    var angle = AngleUnit.radians

    /// Functions that call functions can double the work with each line.
    static let maximumCost = 3000

    private var steps: [MathProgram.Step] = []
    private var callees: [MathProgram] = []
    private var depth = 0
    private var stackSize = 0
    private var cost = 0

    init(values: [String: Double] = [:], functions: [String: MathProgram] = [:], angle: AngleUnit = .radians) {
        self.values = values
        self.functions = functions
        self.angle = angle
    }

    /// Every name in `expression` must be `argument` or have a value.
    func program(for expression: MathExpression, argument: String) throws(MathError) -> MathProgram {
        var compiler = self
        compiler.add(expression, argument)
        guard compiler.cost <= Self.maximumCost else { throw MathError("This is too much to calculate.") }
        return MathProgram(steps: compiler.steps, callees: compiler.callees, degrees: angle == .degrees,
                           stackSize: compiler.stackSize, cost: compiler.cost)
    }

    /// `change` is how much higher the stack is afterwards.
    private mutating func append(_ step: MathProgram.Step, change: Int) {
        steps.append(step)
        cost += 1
        depth += change
        stackSize = max(stackSize, depth)
    }

    private mutating func add(_ expression: MathExpression, _ argument: String) {
        let start = steps.count
        switch expression {
        case .number(let value), .constant(let value): return append(.constant(value), change: 1)
        case .name(let name):
            return append(name == argument ? .argument : .constant(values[name] ?? .nan), change: 1)
        case .ans: return append(.constant(ans ?? .nan), change: 1)
        case .negate(let part):
            add(part, argument)
            append(.negate, change: 0)
        case .percent(let part):
            add(part, argument)
            append(.percent, change: 0)
        case .factorial(let part):
            add(part, argument)
            append(.factorial, change: 0)
        case .function(let function, let part):
            add(part, argument)
            append(.function(function), change: 0)
        case .binary(.power, let base, let exponent):
            add(base, argument)
            if let (numerator, denominator) = wholeFraction(exponent, argument) {
                append(.constant(numerator), change: 1)
                append(.constant(denominator), change: 1)
                append(.fractionalPower, change: -2)
            } else {
                add(exponent, argument)
                append(.binary(.power), change: -1)
            }
        case .binary(let sign, let left, let right):
            add(left, argument)
            add(right, argument)
            append(.binary(sign), change: -1)
        case .call(let name, let part):
            add(part, argument)
            guard let function = functions[name] else { return append(.constant(.nan), change: 0) }
            callees.append(function)
            append(.call(callees.count - 1), change: 0)
            cost = min(cost + function.cost, .max / 4)
        }
        fold(from: start)
    }

    /// Replaces steps without an argument by their result.
    private mutating func fold(from start: Int) {
        let part = steps[start...]
        let isConstant = part.allSatisfy { if case .argument = $0 { false } else { true } }
        guard part.count > 1, cost <= Self.maximumCost,
              isConstant || callOfConstantFunction(part) else { return }
        let program = MathProgram(steps: Array(part), callees: callees, degrees: angle == .degrees,
                                  stackSize: max(stackSize, 1), cost: 0)
        steps.removeSubrange(start...)
        steps.append(.constant(program.value(at: 0)))
    }

    /// `f(x)` where f is the same everywhere.
    private func callOfConstantFunction(_ part: ArraySlice<MathProgram.Step>) -> Bool {
        if case .call(let index) = part.last { callees[index].constant != nil } else { false }
    }

    /// The two sides of an exponent such as 1/3 or -2/n.
    private func wholeFraction(_ exponent: MathExpression, _ argument: String) -> (Double, Double)? {
        switch exponent {
        case .negate(let inner): return wholeFraction(inner, argument).map { (-$0, $1) }
        case .binary(.divide, let top, let bottom):
            guard let top = constant(top, argument), let bottom = constant(bottom, argument),
                  top == top.rounded(), bottom == bottom.rounded(), top != 0, bottom != 0,
                  abs(top) < 1e6, abs(bottom) < 1e6 else { return nil }
            return (top, bottom)
        default: return nil
        }
    }

    private func constant(_ expression: MathExpression, _ argument: String) -> Double? {
        var compiler = MathCompiler(values: values, functions: functions, angle: angle)
        compiler.ans = ans
        return (try? compiler.program(for: expression, argument: argument))?.constant
    }
}
