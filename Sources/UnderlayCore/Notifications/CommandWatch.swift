import Foundation

/// Notices when a command that took long gives the prompt back. It can't tell how the command ended, which only
/// the shell knows.
public struct CommandWatch {
    private static let threshold = Duration.seconds(30)

    private var command: (program: String, start: SuspendingClock.Instant)?

    public init() {}

    /// `running` is the program in the terminal's foreground, or nil for the shell itself. Call it whenever there was output.
    public mutating func update(running: String?, at now: SuspendingClock.Instant = .now) -> (program: String, duration: Duration)? {
        if let running {
            // Another program right after the first belongs to the same line.
            if command == nil { command = (running, now) }
            return nil
        }
        defer { command = nil }
        guard let command, command.start.duration(to: now) >= Self.threshold else { return nil }
        return (command.program, command.start.duration(to: now))
    }
}

/// Such as "42 s", "2 min 14 s" or "1 h 5 min".
public func durationText(_ duration: Duration) -> String {
    let seconds = Int(duration.components.seconds)
    let (large, small) = seconds < 3600 ? ((seconds / 60, "min"), (seconds % 60, "s")) : ((seconds / 3600, "h"), (seconds / 60 % 60, "min"))
    let parts = [large, small].filter { $0.0 > 0 }.map { "\($0.0) \($0.1)" }
    return parts.isEmpty ? "0 s" : parts.joined(separator: " ")
}
