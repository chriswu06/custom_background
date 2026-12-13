import Foundation

public struct CalculatorLine: Identifiable, Equatable, Codable, Sendable {
    public internal(set) var id = UUID()
    public internal(set) var text = ""
    /// An index into the panel's colors. Given once there is something to draw.
    public internal(set) var color: Int?
    public internal(set) var isHidden = false
    /// Kept while the line is being changed. Nil until it has been a slider.
    var slider: SliderRange?

    public static let colorCount = 8
}

/// Everything that is kept between launches.
struct CalculatorState: Equatable, Codable, Sendable {
    var lines: [CalculatorLine]
    var viewport = GraphViewport.home
    var listWidth = 320.0
    var isListShown = true
    var isKeypadShown = false

    static let start = CalculatorState(lines: ["y = x^2 - 3", "y = a x", "a = 1", "12% of 80"].map { CalculatorLine(text: $0) })

    /// What was saved, with damaged parts replaced, or the start if it can't be read.
    init(reading data: Data?) {
        self = .start
        guard let data, var saved = try? JSONDecoder().decode(Self.self, from: data), !saved.lines.isEmpty else { return }
        var seen = Set<UUID>()
        for index in saved.lines.indices {
            if !seen.insert(saved.lines[index].id).inserted { saved.lines[index].id = UUID() }
            if saved.lines[index].slider?.isValid == false { saved.lines[index].slider = nil }
            if let color = saved.lines[index].color, !(0..<CalculatorLine.colorCount).contains(color) { saved.lines[index].color = nil }
        }
        if !saved.viewport.isValid { saved.viewport = .home }
        if !(100...3000).contains(saved.listWidth) { saved.listWidth = Self.start.listWidth }
        self = saved
    }

    init(lines: [CalculatorLine]) { self.lines = lines }
}

/// Where the state is kept.
@MainActor
public protocol CalculatorStorage {
    func load() -> Data?
    func save(_ data: Data)
}

public struct DefaultsCalculatorStorage: CalculatorStorage {
    private let defaults: UserDefaults
    private static let key = "calculator.state"

    public init(defaults: UserDefaults = .standard) { self.defaults = defaults }

    public func load() -> Data? { defaults.data(forKey: Self.key) }
    public func save(_ data: Data) { defaults.set(data, forKey: Self.key) }
}

/// For demo mode: forgotten when the app quits.
public final class MemoryCalculatorStorage: CalculatorStorage {
    var data: Data?

    public init() {}

    public func load() -> Data? { data }
    public func save(_ data: Data) { self.data = data }
}

/// The calculator's rows in Settings.
public struct CalculatorSettings: Equatable, Sendable {
    public static let angleKey = "calculator.angle"
    public static let decimalsKey = "calculator.decimals"
    public static let decimalsRange = 1...12

    public var angle = AngleUnit.radians
    public var decimals = 6

    public init(angle: AngleUnit = .radians, decimals: Int = 6) {
        self.angle = angle
        self.decimals = min(max(decimals, Self.decimalsRange.lowerBound), Self.decimalsRange.upperBound)
    }

    public init(defaults: UserDefaults) {
        let decimals = defaults.object(forKey: Self.decimalsKey) as? Int
        self.init(angle: defaults.string(forKey: Self.angleKey).flatMap(AngleUnit.init(rawValue:)) ?? .radians,
                  decimals: decimals ?? 6)
    }
}
