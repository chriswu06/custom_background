import Foundation

/// What the slider under a line such as `a = 2` covers.
public struct SliderRange: Equatable, Codable, Sendable {
    public private(set) var minimum: Double
    public private(set) var maximum: Double
    public private(set) var step: Double

    public init(minimum: Double = -10, maximum: Double = 10, step: Double = 0.1) {
        self.minimum = minimum
        self.maximum = maximum
        self.step = step
    }

    /// False for a range that was stored damaged.
    var isValid: Bool {
        minimum.isFinite && maximum.isFinite && step.isFinite && minimum < maximum && step > 0 && step <= maximum - minimum
    }

    // MARK: Editing. A change that leaves nothing to slide is ignored.

    public mutating func setMinimum(_ value: Double) {
        guard value.isFinite, value < maximum else { return }
        minimum = value
        fitStep()
    }

    public mutating func setMaximum(_ value: Double) {
        guard value.isFinite, value > minimum else { return }
        maximum = value
        fitStep()
    }

    public mutating func setStep(_ value: Double) {
        guard value.isFinite, value > 0, value <= maximum - minimum else { return }
        step = value
    }

    private mutating func fitStep() {
        if step > maximum - minimum { step = pow(10, floor(log10(maximum - minimum)) - 1) }
    }

    /// Wide enough for a value the user typed.
    public func including(_ value: Double) -> SliderRange {
        guard value.isFinite else { return self }
        var range = self
        range.minimum = min(minimum, value)
        range.maximum = max(maximum, value)
        return range
    }

    // MARK: Values

    /// The nearest step from the minimum. Both ends can be reached even if no step falls on them.
    public func snapped(_ value: Double) -> Double {
        if value >= maximum { return maximum }
        if value <= minimum { return minimum }
        let exact = minimum + ((value - minimum) / step).rounded() * step
        let decimals = max(Self.decimals(of: step), Self.decimals(of: minimum))
        return min(NumberText.rounded(exact, decimals: decimals), maximum)
    }

    private static func decimals(of value: Double) -> Int {
        (0...14).first { abs(NumberText.rounded(value, decimals: $0) - value) <= 1e-12 * abs(value) } ?? 14
    }

    /// The line `a = 2` with another number, otherwise as it was typed.
    public static func rewrite(_ text: String, to value: Double) -> String {
        guard let sign = text.firstIndex(of: "=") else { return text }
        let start = text[text.index(after: sign)...].firstIndex { !$0.isWhitespace } ?? text.endIndex
        return text[..<start] + NumberText.string(value, decimals: 14)
    }
}

/// A slider playing by itself, back and forth between its ends.
struct SliderRun: Equatable {
    /// Between the steps too, so that small steps add up.
    private(set) var value: Double
    private var isRising = true
    let range: SliderRange

    /// From one end to the other.
    static let seconds = 5.0

    init(value: Double, range: SliderRange) {
        self.value = value
        self.range = range
    }

    mutating func advance(by seconds: Double) {
        let span = range.maximum - range.minimum
        // Unfolded, the way there and back is a circle of twice the span.
        var place = value - range.minimum
        if !isRising { place = 2 * span - place }
        place = (place + span * seconds / Self.seconds).truncatingRemainder(dividingBy: 2 * span)
        isRising = place < span
        value = range.minimum + (isRising ? place : 2 * span - place)
    }
}
