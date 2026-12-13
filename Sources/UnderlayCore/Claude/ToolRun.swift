import Foundation

/// Runs a command to its end.
public enum ToolRun {
    public struct Failure: LocalizedError, Equatable {
        public let errorDescription: String?
    }

    /// Its output. Throws what it wrote as errors if it failed or took longer than `limit`.
    public static func output(of executable: URL, _ arguments: [String], environment: [String: String], folder: URL,
                              limit: Duration = .seconds(20)) async throws -> Data {
        // It reads like a chat that gets no messages: lines, then the end.
        let process = try ChatProcess(executable: executable, arguments: arguments, environment: environment, folder: folder)
        let timeout = Task {
            try await Task.sleep(for: limit)
            process.endNow()
        }
        defer { timeout.cancel() }
        var output = Data()
        for await part in process.output {
            switch part {
            case .line(let line): output += line + [10]
            case .ended(0, _): return output
            case .ended(let code, let errors):
                let text = errors.trimmingCharacters(in: .whitespacesAndNewlines)
                throw Failure(errorDescription: !text.isEmpty ? text
                    : code == nil ? "Claude Code didn't answer in time." : "Claude Code ended with code \(code!).")
            }
        }
        throw CancellationError()
    }
}
