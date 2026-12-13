import Foundation

/// How a terminal's program ended by itself.
public struct TerminalExit: Equatable, Sendable {
    /// Nil if a signal ended it.
    public let code: Int32?
    public let duration: Duration
    /// Whether the user had typed anything.
    public let hadInput: Bool

    public init(code: Int32?, duration: Duration, hadInput: Bool) {
        self.code = code
        self.duration = duration
        self.hadInput = hadInput
    }

    /// Whether it never really started. Doing the same again at once would only repeat it.
    public var isFailedStart: Bool { !hadInput && duration < .seconds(5) }

    public var reason: String { code.map { "exit code \($0)" } ?? "ended by a signal" }
}
