import Foundation

/// Numbers as the calculator shows them. What it writes can be typed back in.
public enum NumberText {
    /// Rounded to `decimals`, without trailing zeros. Very large numbers, and small ones that rounding
    /// would spoil, as 1.2e-7.
    public static func string(_ value: Double, decimals: Int) -> String {
        if value.isNaN { return "undefined" }
        guard value.isFinite else { return "too large" }
        guard value != 0 else { return "0" }
        let size = abs(value)
        let rounded = rounded(value, decimals: decimals)
        let isSpoiled = abs(rounded - value) > 1e-9 * size
        let isSmall = size < min(0.001, pow(10, Double(2 - decimals)))
        if size >= 1e15 || (isSpoiled && (rounded == 0 || isSmall)) {
            return scientific(value, decimals: decimals)
        }
        return plain(value, decimals: decimals)
    }

    /// A position on the graph. `span` is the width or height of the view: what is tiny next to it is 0,
    /// and digits that would only be noise are left out.
    public static func coordinate(_ value: Double, decimals: Int, span: Double) -> String {
        let noise = span * 1e-8
        guard value.isFinite, noise > 0, noise.isFinite else { return string(value, decimals: decimals) }
        if abs(value) < noise { return "0" }
        return string(value, decimals: max(0, min(decimals, Int(-log10(noise)))))
    }

    public static func point(_ point: GraphPoint, decimals: Int, xSpan: Double, ySpan: Double) -> String {
        "(\(coordinate(point.x, decimals: decimals, span: xSpan)), \(coordinate(point.y, decimals: decimals, span: ySpan)))"
    }

    static func rounded(_ value: Double, decimals: Int) -> Double {
        Double(plain(value, decimals: decimals)) ?? value
    }

    /// Half is rounded away from zero, judged by the 15 digits that a `Double` holds: 2.675 becomes 2.68
    /// although it is stored a little below.
    static func plain(_ value: Double, decimals: Int) -> String {
        guard let exact = Decimal(string: String(format: "%.15g", value), locale: Locale(identifier: "en_US_POSIX")) else {
            return String(value)
        }
        var (source, result) = (exact, Decimal())
        NSDecimalRound(&result, &source, decimals, .plain)
        return result.isZero ? "0" : NSDecimalString(&result, Locale(identifier: "en_US_POSIX"))
    }

    static func scientific(_ value: Double, decimals: Int) -> String {
        let parts = String(format: "%.\(min(decimals, 14))e", value).split(separator: "e")
        guard parts.count == 2, let exponent = Int(parts[1]) else { return String(value) }
        var digits = String(parts[0])
        if digits.contains(".") {
            while digits.hasSuffix("0") { digits.removeLast() }
            if digits.hasSuffix(".") { digits.removeLast() }
        }
        return "\(digits)e\(exponent)"
    }
}
