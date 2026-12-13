import Foundation

public enum AngleUnit: String, CaseIterable, Sendable {
    case radians, degrees
}

/// The functions that are built in.
enum MathFunction: String, Sendable {
    case sin, cos, tan, sec, csc, cot
    case asin, acos, atan, asec, acsc, acot
    case sinh, cosh, tanh, sech, csch, coth
    case asinh, acosh, atanh, asech, acsch, acoth
    case sqrt, cbrt, exp, ln, log
    case abs, round, floor, ceil
    case min, max, mod

    /// Every spelling that is understood.
    static let byName: [String: MathFunction] = {
        var names: [String: MathFunction] = [:]
        for function in all { names[function.rawValue] = function }
        for function in all where function.rawValue.hasPrefix("a") && function != .abs {
            names["arc" + function.rawValue.dropFirst()] = function // arcsin, arcsinh
        }
        for function in [asinh, acosh, atanh] { names["ar" + function.rawValue.dropFirst()] = function }
        return names
    }()

    private static let all: [MathFunction] = [
        sin, cos, tan, sec, csc, cot, asin, acos, atan, asec, acsc, acot, sinh, cosh, tanh, sech, csch, coth,
        asinh, acosh, atanh, asech, acsch, acoth, sqrt, cbrt, exp, ln, log, abs, round, floor, ceil, min, max, mod,
    ]

    /// What `sin^-1` means. Nil where -1 could also be a power.
    var inverse: MathFunction? {
        switch self {
        case .sin: .asin
        case .cos: .acos
        case .tan: .atan
        case .sec: .asec
        case .csc: .acsc
        case .cot: .acot
        case .sinh: .asinh
        case .cosh: .acosh
        case .tanh: .atanh
        case .sech: .asech
        case .csch: .acsch
        case .coth: .acoth
        default: nil
        }
    }

    // MARK: Values

    /// The value for one argument. Not a number where the function is undefined.
    func value(_ x: Double, degrees: Bool) -> Double {
        switch self {
        case .sin: Self.sine(x, degrees)
        case .cos: Self.cosine(x, degrees)
        case .tan: Self.quotient(Self.sine(x, degrees), Self.cosine(x, degrees))
        case .sec: Self.quotient(1, Self.cosine(x, degrees))
        case .csc: Self.quotient(1, Self.sine(x, degrees))
        case .cot: Self.quotient(Self.cosine(x, degrees), Self.sine(x, degrees))
        case .asin: Self.angle(Foundation.asin(x), degrees)
        case .acos: Self.angle(Foundation.acos(x), degrees)
        case .atan: Self.angle(Foundation.atan(x), degrees)
        case .asec: Self.angle(Foundation.acos(Self.quotient(1, x)), degrees)
        case .acsc: Self.angle(Foundation.asin(Self.quotient(1, x)), degrees)
        case .acot: Self.angle(x.isNaN ? .nan : Foundation.atan2(1, x), degrees) // 0 to π, without a jump at 0
        case .sinh: Foundation.sinh(x)
        case .cosh: Foundation.cosh(x)
        case .tanh: Foundation.tanh(x)
        case .sech: 1 / Foundation.cosh(x)
        case .csch: Self.quotient(1, Foundation.sinh(x))
        case .coth: Self.quotient(1, Foundation.tanh(x))
        case .asinh: Foundation.asinh(x)
        case .acosh: Foundation.acosh(x)
        case .atanh: Self.areaTangent(x)
        case .asech: Foundation.acosh(Self.quotient(1, x))
        case .acsch: Foundation.asinh(Self.quotient(1, x))
        case .acoth: Self.areaTangent(Self.quotient(1, x))
        case .sqrt: x.squareRoot()
        case .cbrt: Foundation.cbrt(x)
        case .exp: Foundation.exp(x)
        case .ln: x > 0 ? Foundation.log(x) : .nan
        case .log: x > 0 ? nearlyInteger(Foundation.log10(x)) : .nan
        case .abs: Swift.abs(x)
        case .round: x.rounded(.toNearestOrAwayFromZero)
        case .floor: nearlyInteger(x).rounded(.down)
        case .ceil: nearlyInteger(x).rounded(.up)
        case .min, .max: x
        case .mod: .nan
        }
    }

    static func quotient(_ a: Double, _ b: Double) -> Double { b == 0 ? .nan : a / b }

    private static func areaTangent(_ x: Double) -> Double { Swift.abs(x) < 1 ? Foundation.atanh(x) : .nan }

    private static func angle(_ radians: Double, _ degrees: Bool) -> Double { degrees ? radians * 180 / .pi : radians }

    /// Exact at every quarter turn. In radians the argument itself is rounded there, so a result no larger
    /// than that rounding is 0: `sin(pi)`.
    private static func sine(_ x: Double, _ degrees: Bool) -> Double {
        if degrees { return __sinpi(x.remainder(dividingBy: 360) / 180) }
        let value = Foundation.sin(x)
        return Swift.abs(value) < x.ulp && Swift.abs(x) > 1 ? 0 : value
    }

    private static func cosine(_ x: Double, _ degrees: Bool) -> Double {
        if degrees { return __cospi(x.remainder(dividingBy: 360) / 180) }
        let value = Foundation.cos(x)
        return Swift.abs(value) < x.ulp ? 0 : value
    }
}

// MARK: Arithmetic

/// `x`, or the whole number it misses only by rounding, such as 4.35 · 100 = 434.99999999999994.
func nearlyInteger(_ x: Double) -> Double {
    let whole = x.rounded()
    return abs(x - whole) <= 4 * whole.ulp ? whole : x
}

/// The difference of two nearly equal numbers is often only their rounding: 0.1 + 0.2 - 0.3 is 0.
/// Whole numbers have none.
func tidySum(_ a: Double, _ b: Double) -> Double {
    let sum = a + b
    guard abs(sum) <= 4 * max(abs(a), abs(b)).ulp, sum != 0 else { return sum }
    return a == a.rounded() && b == b.rounded() ? sum : 0
}

func power(_ base: Double, _ exponent: Double) -> Double {
    base == 0 && exponent < 0 ? .nan : pow(base, exponent)
}

/// `base` to the power `numerator / denominator`, both whole. With an odd denominator that is real for
/// a negative base too: (-8)^(1/3) = -2.
func power(_ base: Double, numerator: Double, denominator: Double) -> Double {
    guard denominator != 0 else { return .nan }
    var (p, q) = (abs(numerator), abs(denominator))
    while q != 0 { (p, q) = (q, p.truncatingRemainder(dividingBy: q)) }
    let sign = denominator < 0 ? -1.0 : 1
    let (top, bottom) = (sign * numerator / p, sign * denominator / p)
    if bottom == 3 { return power(cbrt(base), top) }
    guard base < 0, bottom.truncatingRemainder(dividingBy: 2) != 0 else { return power(base, top / bottom) }
    let size = power(-base, top / bottom)
    return top.truncatingRemainder(dividingBy: 2) == 0 ? size : -size
}

func logarithm(_ x: Double, base: Double) -> Double {
    guard x > 0, base > 0, base != 1 else { return .nan }
    if base == 2 { return nearlyInteger(log2(x)) }
    if base == 10 { return nearlyInteger(log10(x)) }
    return nearlyInteger(log(x) / log(base))
}

/// The remainder with the sign of `b`.
func modulo(_ a: Double, _ b: Double) -> Double {
    guard b != 0 else { return .nan }
    var rest = a.truncatingRemainder(dividingBy: b)
    if rest != 0, (rest < 0) != (b < 0) { rest += b }
    let isWhole = a == a.rounded() && b == b.rounded()
    let dust = 4 * max(abs(a), abs(b)).ulp
    return !isWhole && (abs(rest) <= dust || abs(rest - b) <= dust) ? 0 : rest
}

/// Between whole numbers it follows the gamma function. Undefined for -1, -2, …
func factorial(_ x: Double) -> Double {
    guard x == x.rounded() else { return tgamma(x + 1) }
    if x < 0 { return .nan }
    if x > 170 { return .infinity }
    return factorials[Int(x)]
}

private let factorials: [Double] = (1...170).reduce(into: [1]) { $0.append($0[$0.count - 1] * Double($1)) }
