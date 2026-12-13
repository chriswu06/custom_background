/// What a line says, before names have values.
indirect enum MathExpression: Equatable, Sendable {
    case number(Double)
    /// π or e
    case constant(Double)
    case name(String)
    case ans
    case negate(MathExpression)
    case percent(MathExpression)
    case factorial(MathExpression)
    case binary(MathOperator, MathExpression, MathExpression)
    /// A built-in function of one argument.
    case function(MathFunction, MathExpression)
    /// A function the user defined.
    case call(String, MathExpression)

    /// Visits this part and every part inside it, from left to right.
    func forEach(_ visit: (MathExpression) -> Void) {
        visit(self)
        switch self {
        case .number, .constant, .name, .ans: break
        case .negate(let part), .percent(let part), .factorial(let part), .function(_, let part), .call(_, let part):
            part.forEach(visit)
        case .binary(_, let left, let right):
            left.forEach(visit)
            right.forEach(visit)
        }
    }
}

enum MathOperator: Sendable {
    case add, subtract, multiply, divide, power
    /// `200 + 10%`: the percentage is of the left side.
    case addPercent, subtractPercent
    case logarithm, minimum, maximum, modulo

    func value(_ a: Double, _ b: Double) -> Double {
        switch self {
        case .add: tidySum(a, b)
        case .subtract: tidySum(a, -b)
        case .multiply: a * b
        case .divide: MathFunction.quotient(a, b)
        case .power: UnderlayCore.power(a, b)
        case .addPercent: a + a * b
        case .subtractPercent: a - a * b
        case .logarithm: UnderlayCore.logarithm(a, base: b)
        case .minimum: a.isNaN || b.isNaN ? .nan : Swift.min(a, b)
        case .maximum: a.isNaN || b.isNaN ? .nan : Swift.max(a, b)
        case .modulo: UnderlayCore.modulo(a, b)
        }
    }
}
