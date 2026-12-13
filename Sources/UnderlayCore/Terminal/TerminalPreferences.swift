import Foundation

public struct TerminalPreferences: Equatable, Sendable {
    public enum Key {
        public static let fontSize = "terminal.fontSize"
        public static let optionAsMeta = "terminal.optionAsMeta"
        public static let scrollback = "terminal.scrollback"
    }

    public static let standard = TerminalPreferences(fontSize: 13, optionAsMeta: false, scrollback: 10_000)
    public static let fontSizes = 9.0...32.0
    public static let scrollbacks = 0...200_000

    public var fontSize: Double
    /// Off, Option types accents and special characters, as it does elsewhere.
    public var optionAsMeta: Bool
    /// The lines kept above the visible ones.
    public var scrollback: Int

    init(fontSize: Double, optionAsMeta: Bool, scrollback: Int) {
        self.fontSize = fontSize
        self.optionAsMeta = optionAsMeta
        self.scrollback = scrollback
    }

    public init(_ defaults: UserDefaults = .standard) {
        let standard = Self.standard
        let fontSize = defaults.object(forKey: Key.fontSize) as? Double ?? standard.fontSize
        let scrollback = defaults.object(forKey: Key.scrollback) as? Int ?? standard.scrollback
        self.init(fontSize: min(max(fontSize, Self.fontSizes.lowerBound), Self.fontSizes.upperBound),
                  optionAsMeta: defaults.bool(forKey: Key.optionAsMeta),
                  scrollback: min(max(scrollback, Self.scrollbacks.lowerBound), Self.scrollbacks.upperBound))
    }
}
