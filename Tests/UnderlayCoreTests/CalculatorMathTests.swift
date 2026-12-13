import Foundation
import Testing
@testable import UnderlayCore

/// What one or more lines show. The last line's result is returned.
private func result(_ lines: String..., angle: AngleUnit = .radians) -> LineResult {
    var sheet = Worksheet()
    return sheet.solve(lines, angle: angle).last!
}

private func value(_ text: String, angle: AngleUnit = .radians) -> Double? {
    if case .answer(let value) = result(text, angle: angle) { return value }
    return nil
}

private func message(_ text: String) -> String? { result(text).error?.message }

private func isClose(_ text: String, _ expected: Double, angle: AngleUnit = .radians) -> Bool {
    guard let value = value(text, angle: angle) else { return false }
    return abs(value - expected) <= 1e-12 * max(1, abs(expected))
}

@Suite struct CalculatorMathTests {
    @Test(arguments: [
        ("2+3", 5), ("2 - 3 - 4", -5), ("2*3+4", 10), ("2+3*4", 14), ("12/4/3", 1), ("2(3+4)^2", 98),
        ("-2^2", -4), ("(-2)^2", 4), ("2^3^2", 512), ("2^-1", 0.5), ("2^-2^2", 0.0625), ("2*-3", -6), ("2--3", 5),
        ("--2", 2), ("+5", 5), ("-5!", -120), ("2^3!", 64), ("3!^2", 36), ("3!!", 720), ("0!", 1),
        ("10-2^2*2", 2), ("((((7))))", 7), ("[2+3]*2", 10), ("0^0", 1), (" 7 ", 7),
    ] as [(String, Double)])
    func arithmeticAndPrecedence(text: String, expected: Double) {
        #expect(value(text) == expected)
    }

    @Test(arguments: [
        ("2(3)", 6), ("(2)(3)", 6), ("(2)3", 6), ("2pi", 2 * .pi), ("2 pi", 2 * .pi), ("2π", 2 * .pi), ("2e", 2 * M_E),
        ("1/2(4)", 2), ("2^2(3)", 12), ("2sqrt(9)", 6), ("sqrt(9)2", 6), ("3|-2|", 6), ("(1+1)|3|", 6), ("5!2", 240),
        ("2^-1(4)", 2), ("pi(2)", 2 * .pi), ("e^2(3)", exp(2) * 3), ("-2(3)", -6),
    ] as [(String, Double)])
    func impliedMultiplication(text: String, expected: Double) {
        #expect(isClose(text, expected))
    }

    /// `1/2x` is (1/2)·x: implied multiplication has the rank of × and ÷, read from the left.
    @Test func impliedMultiplicationDoesNotBindTighterThanDivision() {
        #expect(result("x = 1", "1/2pi").answer == 0.5 * .pi)
        #expect(result("a = 4", "1/2a").answer == 2)
        #expect(result("a = 3", "a(a+1)").answer == 12)
        #expect(result("a = 3", "2a^2").answer == 18)
    }

    @Test(arguments: [
        ("1.2e3", 1200), ("1.2E3", 1200), ("2e3", 2000), ("2e-3", 0.002), ("2e+3", 2000), ("2e + 3", 2 * M_E + 3), ("2e - 3", 2 * M_E - 3),
        ("2e(3)", 6 * M_E), ("e", M_E), ("e^1", M_E), ("2e^2", 2 * exp(2)), (".5", 0.5), ("5.", 5), ("0.1+0.2", 0.3),
        ("1.5e2pi", 150 * .pi),
    ] as [(String, Double)])
    func numbersAndTheConstantE(text: String, expected: Double) {
        #expect(isClose(text, expected))
    }

    @Test func decimalComma() {
        #expect(value("3,5") == 3.5)
        #expect(value("3,5 + 1,25") == 4.75)
        #expect(value("0,125") == 0.125)
        // In brackets a comma separates.
        #expect(value("max(3,5)") == 5)
        #expect(result("(3,5)").point == .init(x: 3, y: 5))
        // Could be a thousand, so it is not guessed.
        #expect(message("1,000") == "Write 1000 without the comma, or 1.000 with a point.")
        #expect(message("1,234.5 + 2") == "Write 1234.5 without the comma.")
        #expect(message("1,234,567") == "Write 1234567 without the comma.")
        #expect(message("3, 5") == "Unexpected comma.")
    }

    @Test(arguments: [
        ("50%", 0.5), ("12% of 80", 9.6), ("200 + 10%", 220), ("200 - 10%", 180), ("200 * 10%", 20), ("200 / 10%", 2000),
        ("100 + 10% + 10%", 121), ("5 + 12% of 80", 14.6), ("12% of 80 + 5", 14.6), ("(100+100) - 25%", 150), ("10% + 5%", 0.15),
        ("2*100 + 10%", 220), ("200 + 10%*2", 200.2), ("200 + -10%", 180), ("10%(50)", 5), ("5 of 3", 15), ("100 + (5+5)%", 110),
    ] as [(String, Double)])
    func percent(text: String, expected: Double) {
        #expect(isClose(text, expected))
    }

    @Test func percentIsNotTheRemainder() {
        #expect(message("10 % 3") == "For the remainder write mod(10, 3). For a share write 10% of 3.")
        #expect(value("mod(10, 3)") == 1)
    }

    @Test(arguments: [
        ("sin(pi/2)", 1), ("sin 0", 0), ("3 sin 0 + 1", 1), ("cos 0 + 1", 2), ("sin^2(2) + cos^2(2)", 1), ("sin(2)^2 + cos(2)^2", 1),
        ("sin^-1(1)", .pi / 2), ("sin^(-1)(1)", .pi / 2), ("asin(1)", .pi / 2), ("arcsin(1)", .pi / 2), ("cos^-1(0)", .pi / 2),
        ("tan^-1(1)", .pi / 4), ("sin^-2(2)", pow(sin(2), -2)), ("sin 2*3", sin(2) * 3), ("sin 2(3)", sin(6)), ("sin 2^2", sin(4)), ("sin 2/2", sin(2) / 2),
        ("sin -1", sin(-1)), ("-sin 1", -sin(1)), ("sin 1 cos 1", sin(1) * cos(1)), ("sin(1)cos(1)", sin(1) * cos(1)),
        ("sin cos 1", sin(cos(1))), ("sinh(1)", sinh(1)), ("cosh 1", cosh(1)), ("tanh 1", tanh(1)), ("asinh 1", asinh(1)),
        ("acosh 2", acosh(2)), ("atanh 0.5", atanh(0.5)), ("sinh^-1(1)", asinh(1)), ("sec 1", 1 / cos(1)), ("csc 1", 1 / sin(1)),
        ("cot 1", 1 / tan(1)), ("acot(-1)", 3 * .pi / 4), ("asec 2", acos(0.5)), ("acsc 2", asin(0.5)), ("sech 1", 1 / cosh(1)), ("csch 1", 1 / sinh(1)),
        ("coth 1", 1 / tanh(1)), ("asech 0.5", acosh(2)), ("acsch 2", asinh(0.5)), ("acoth 2", atanh(0.5)),
        ("sin2pi", 0), ("Sin(0)", 0), ("PI", .pi),
    ] as [(String, Double)])
    func trigonometry(text: String, expected: Double) {
        #expect(isClose(text, expected))
    }

    @Test func trigonometryIsExactWhereItLooksExact() {
        #expect(value("sin(pi)") == 0)
        #expect(value("sin(100000pi)") == 0)
        #expect(value("cos(pi/2)") == 0)
        #expect(value("tan(pi)") == 0)
        #expect(value("tan(pi/2)")?.isNaN == true)
        #expect(value("sin(1e-19)") == 1e-19)
        #expect(value("sin(180)", angle: .degrees) == 0)
        #expect(value("cos(90)", angle: .degrees) == 0)
        #expect(value("tan(90)", angle: .degrees)?.isNaN == true)
        #expect(value("tan(45)", angle: .degrees) == 1)
        #expect(value("sin(360000000030)", angle: .degrees).map { abs($0 - 0.5) < 1e-15 } == true)
        #expect(isClose("sin(30)", 0.5, angle: .degrees))
        #expect(isClose("asin(0.5)", 30, angle: .degrees))
        #expect(isClose("atan(1)", 45, angle: .degrees))
        #expect(isClose("acot(1)", 45, angle: .degrees))
        #expect(isClose("sinh(1)", sinh(1), angle: .degrees)) // not an angle
    }

    @Test(arguments: [
        ("sqrt(2)", 2.0.squareRoot()), ("√2", 2.0.squareRoot()), ("√(9)", 3), ("√9+1", 4), ("2√9", 6), ("√4^2", 4), ("cbrt(-27)", -3),
        ("sqrt 16", 4), ("log(1000)", 3), ("log 100", 2), ("ln(e^2)", 2), ("log_2(8)", 3), ("log(8, 2)", 3), ("log_2 8", 3), ("log2(8)", 3),
        ("log10(1000)", 3), ("log_(1+1)(8)", 3), ("log_0.5(8)", -3), ("log(1000, 10)", 3), ("log(125, 5)", 3), ("exp(1)", M_E),
        ("ln^2(e)", 1), ("8^(1/3)", 2), ("(-8)^(1/3)", -2), ("(-8)^(2/3)", 4), ("(-8)^(-1/3)", -0.5), ("(-32)^(1/5)", -2), ("(-8)^(2/6)", -2),
        ("2²", 4), ("2³+1", 9), ("2¹⁰", 1024), ("2⁻¹", 0.5),
    ] as [(String, Double)])
    func rootsPowersAndLogarithms(text: String, expected: Double) {
        #expect(isClose(text, expected))
    }

    @Test(arguments: [
        ("abs(-3)", 3), ("|-3|", 3), ("|2-5|*2", 6), ("||-3|-5|", 2), ("|-2||-3|", 6), ("2|3|4", 24), ("|(|-1|)|", 1), ("-|3|", -3), ("|3|^2", 9),
        ("round(2.5)", 3), ("round(-2.5)", -3), ("round(2.4)", 2), ("floor(-2.5)", -3), ("ceil(-2.5)", -2), ("ceil(2.1)", 3),
        ("floor(4.35*100)", 435), ("ceil(1.1*10/11*1000)", 1000), ("floor(2.999)", 2),
        ("min(3, 1, 2)", 1), ("max(3, 1, 2)", 3), ("max(-1, 1)^2", 1), ("min(4)", 4), ("mod(7, 3)", 1), ("mod(-7, 3)", 2), ("mod(7, -3)", -2),
        ("mod(0.3, 0.1)", 0), ("mod(5.5, 2)", 1.5), ("mod(1e15, 7)", 1e15.truncatingRemainder(dividingBy: 7)),
        ("20!", 2432902008176640000), ("170!", 7.257415615307994e306), ("0.5!", 0.886226925452758),
        ("6×7", 42), ("6·7", 42), ("6÷4", 1.5), ("6−4", 2), ("6–4", 2),
    ] as [(String, Double)])
    func otherFunctionsAndSigns(text: String, expected: Double) {
        #expect(isClose(text, expected))
    }

    @Test(arguments: ["1/0", "0/0", "-1/0", "√-1", "sqrt(-1)", "ln(0)", "ln(-1)", "log(0)", "0^-1", "(-1)^0.5", "(-8)^(1/2)", "(-1)!", "mod(1, 0)",
                      "asin(2)", "acosh(0.5)", "atanh(1)", "log(8, 1)", "log(8, -2)", "csc(0)", "cot(0)", "asec(0)", "max(1, 0/0)", "|0/0|", "1/(0.1+0.2-0.3)",
                      "floor(0/0)", "coth(0)"])
    func undefinedResults(text: String) {
        #expect(value(text)?.isNaN == true)
    }

    @Test func tooLargeIsNotUndefined() {
        #expect(value("10^400") == .infinity)
        #expect(value("171!") == .infinity)
        #expect(value("-10^400") == -.infinity)
        #expect(value("exp(1000)") == .infinity)
        #expect(value("10^-400") == 0)
    }

    @Test func cancellationLeavesNoDust() {
        #expect(value("0.1 + 0.2 - 0.3") == 0)
        #expect(value("1 - 0.9 - 0.1") == 0)
        #expect(value("sqrt(2)^2 - 2") == 0)
        // Real differences stay.
        #expect(value("1.000001 - 1").map { abs($0 - 1e-6) < 1e-15 } == true)
        #expect(value("9007199254740991 - 9007199254740990") == 1)
        #expect(value("1e-20 - 2e-20").map { abs($0 + 1e-20) < 1e-30 } == true)
    }

    @Test(arguments: [
        ("2+", "Something is missing after +."), ("2*", "Something is missing after ×."), ("*2", "Something is missing before ×."), ("2^", "Something is missing after ^."),
        ("-", "Something is missing after −."), ("(2+3", "Missing )"), ("sin(2", "Missing )"), ("2+3)", "Missing ("), ("|2", "Missing |"), ("(|2)", "Missing |"),
        ("()", "There is nothing between ( and )."), ("sin", "sin needs a value, such as sin(2)."), ("sin()", "There is nothing between ( and )."),
        ("sin + 2", "sin needs a value, such as sin(2)."), ("mod(7)", "mod needs two values, such as mod(7, 3)."), ("mod 7", "mod needs two values, such as mod(7, 3)."),
        ("sin(1, 2)", "sin takes only one value."), ("max 3", "max needs brackets, such as max(2, 3)."), ("log(1, 2, 3)", "log takes a value and a base, such as log(8, 2)."),
        ("2 3", "There is no sign between 2 and 3."), ("1.2.3", "1.2.3 is not a number."), ("√9 2", "There is no sign between 9 and 2."), ("2 $ 3", "$ can't be used here."), ("2 < 3", "< can't be used here."),
        ("2 = 3", "Write a name before =, as in a = 2."), ("y = 2 = 3", "A line can have only one =."), ("= 2", "Write a name before =, as in a = 2."),
        ("a =", "Something is missing after =."), ("y =", "Something is missing after =."), ("log_(8)", "log needs a value, such as log_2(8)."),
        ("log^-1(2)", "log^-1 can be read in two ways. Write 1/log(…) instead."), ("cosine(2)", "cosine is not defined."), ("hello", "hello is not defined."),
        ("a2 = 5", "A number in a name goes after _, as in a_2."), ("2!3!!*", "Something is missing after ×."), ("of", "Something is missing before of."),
        ("5, 6", "Unexpected comma."), ("2 + (3, 4)", "A point has to be alone on its line."), ("(1, 2, 3)", "A point has two numbers, as in (2, 3)."),
    ])
    func errorsSayWhatIsWrong(text: String, expected: String) {
        #expect(message(text) == expected)
    }

    @Test func hugeInputIsRefusedInsteadOfCrashing() {
        #expect(message(String(repeating: "(", count: 400)) == "There are too many brackets.")
        #expect(message(String(repeating: "-", count: 400) + "1") == "There are too many brackets.")
        #expect(message(String(repeating: "1+", count: 600) + "1") == "This line is too long.")
        #expect(value(String(repeating: "1+", count: 499) + "1") == 500)
        #expect(value(String(repeating: "2^", count: 50) + "1") == .infinity)
    }

    /// Whatever is typed gives a result or an error, never a crash or a hang.
    @Test func garbageIsSurvived() {
        let pieces = ["x", "y", "a", "f", "e", "2", "3.5", ".", ",", "(", ")", "|", "+", "-", "*", "/", "^", "!", "%", "=", " ", "sin", "log", "_", "max", "mod", "ans", "of", "√", "²", "⁻", "π", "a_1", "f(", "log_2", "1e9", "E", "&", "é", "🙂"]
        var random = SeededRandom(seed: 3)
        var curves = 0
        for _ in 0..<4000 {
            let lines = (0..<4).map { _ in (0..<Int.random(in: 0...9, using: &random)).map { _ in pieces.randomElement(using: &random)! }.joined() }
            var sheet = Worksheet()
            for case .curve(let program) in sheet.solve(["a = 2", "f(x) = x^2"] + lines, angle: .radians).dropFirst(2) {
                curves += 1
                _ = CurveSampler(viewport: .home, size: CGSize(width: 40, height: 40)).segments(of: program)
                if curves % 10 == 0 { _ = InterestFinder(xRange: -3...3, yRange: -3...3).points(of: [program]) }
            }
        }
        #expect(curves > 100)
    }

    /// Random expressions with only the brackets they need, against the same arithmetic in Swift.
    @Test func randomExpressionsMatchSwift() {
        var random = SeededRandom(seed: 7)
        var compared = 0
        for _ in 0..<3000 {
            let (text, expected, _) = random.expression(depth: 5)
            guard expected.isFinite, abs(expected) < 1e12 else { continue }
            let actual = value(text) ?? .nan
            #expect(abs(actual - expected) <= 1e-9 * max(1, abs(expected)), "\(text) = \(actual), not \(expected)")
            compared += 1
        }
        #expect(compared > 2000)
    }
}

extension LineResult {
    var answer: Double? { if case .answer(let value) = self { value } else { nil } }
    var point: GraphPoint? { if case .point(let point) = self { point } else { nil } }
    var curve: MathProgram? { if case .curve(let program) = self { program } else { nil } }
    var error: MathError? { if case .error(let error) = self { error } else { nil } }
    var variable: (value: Double, isLiteral: Bool)? {
        if case .variable(let value, let isLiteral) = self { (value, isLiteral) } else { nil }
    }
}

struct SeededRandom: RandomNumberGenerator {
    var state: UInt64
    init(seed: UInt64) { state = seed }

    mutating func next() -> UInt64 { // SplitMix64
        state &+= 0x9E3779B97F4A7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        return z ^ (z >> 31)
    }

    /// Text, value and rank: 0 sum, 1 product, 2 minus sign, 3 power, 4 atom.
    mutating func expression(depth: Int) -> (String, Double, Int) {
        func wrap(_ part: (String, Double, Int), atLeast rank: Int) -> String { part.2 < rank ? "(\(part.0))" : part.0 }
        guard depth > 0, Int.random(in: 0..<6, using: &self) > 0 else {
            let number = Double(Int.random(in: 0...99, using: &self)) / 10
            return ("\(number)", number, 4)
        }
        let a = expression(depth: depth - 1), b = expression(depth: depth - 1)
        switch Int.random(in: 0..<9, using: &self) {
        case 0: return ("\(wrap(a, atLeast: 0))+\(wrap(b, atLeast: 1))", a.1 + b.1, 0)
        case 1: return ("\(wrap(a, atLeast: 0)) - \(wrap(b, atLeast: 1))", a.1 - b.1, 0)
        case 2: return ("\(wrap(a, atLeast: 1))*\(wrap(b, atLeast: 2))", a.1 * b.1, 1)
        case 3: return ("\(wrap(a, atLeast: 1))/\(wrap(b, atLeast: 2))", b.1 == 0 ? .nan : a.1 / b.1, 1)
        case 4: return ("\(wrap(a, atLeast: 1))(\(b.0))", a.1 * b.1, 1)
        case 5: return ("-\(wrap(a, atLeast: 3))", -a.1, 2)
        case 6:
            let exponent = Int.random(in: -2...3, using: &self)
            return ("\(wrap(a, atLeast: 4))^\(exponent)", a.1 == 0 && exponent < 0 ? .nan : pow(a.1, Double(exponent)), 3)
        case 7: return ("sin(\(a.0))", sin(a.1), 4)
        default: return ("|\(a.0)|", abs(a.1), 4)
        }
    }
}
