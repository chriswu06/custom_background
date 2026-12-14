import Foundation
import Observation

public enum GitHubProblem: Error, Equatable, Sendable {
    /// `gh` isn't installed.
    case noTool
    /// `gh` is signed out, or its sign-in is no longer good.
    case signedOut
    case failed(String)
}

/// Asks GitHub through its command line tool, which has the sign-in.
public struct GitHubClient: Sendable {
    private let run: @Sendable ([String]) async throws -> CommandResult

    /// `run` gets the arguments for `gh`, and throws `CocoaError(.fileNoSuchFile)` if there is none.
    public init(run: @escaping @Sendable ([String]) async throws -> CommandResult) { self.run = run }

    /// With the `gh` on this Mac.
    public static let installed = GitHubClient { arguments in
        guard let tool = ToolLocator.find("gh") else { throw CocoaError(.fileNoSuchFile) }
        return try await runCommand(tool, arguments, environment: ["GH_PROMPT_DISABLED": "1", "GH_NO_UPDATE_NOTIFIER": "1", "NO_COLOR": "1"])
    }

    public func overview() async throws(GitHubProblem) -> GitHubOverview {
        let result: CommandResult
        do {
            result = try await run(["api", "graphql", "-f", "query=\(GitHubOverview.query)"])
        } catch let error as CocoaError where error.code == .fileNoSuchFile {
            throw .noTool
        } catch {
            throw .failed(error.localizedDescription)
        }
        // Next to an answer there can be errors, such as about an organization that wants another sign-in.
        if let overview = try? GitHubOverview(answer: result.output) { return overview }
        guard result.status != 0 else { throw .failed("GitHub’s answer couldn’t be read.") }
        if result.status == 4 || result.errors.contains("HTTP 401") || result.errors.contains("gh auth login") { throw .signedOut }
        let line = result.errors.split(separator: "\n").first.map(String.init) ?? ""
        throw .failed(line.isEmpty ? "GitHub didn’t answer." : line)
    }
}

@MainActor @Observable
public final class GitHubModel {
    private static let freshness: TimeInterval = 2 * 60
    /// After a failure, such as right after the Mac woke up without a network.
    private static let pause: TimeInterval = 15

    public private(set) var overview: GitHubOverview?
    public private(set) var problem: GitHubProblem?
    public private(set) var isLoading = false

    @ObservationIgnored private let now: () -> Date
    @ObservationIgnored private let load: () async throws(GitHubProblem) -> GitHubOverview
    @ObservationIgnored private var asked: Date?

    public init(now: @escaping () -> Date = { .now }, load: @escaping () async throws(GitHubProblem) -> GitHubOverview) {
        self.now = now
        self.load = load
    }

    /// Asks if the last time was a while ago, or `always`.
    public func refresh(always: Bool = false) async {
        guard !isLoading else { return }
        if !always, let asked, now().timeIntervalSince(asked) < (problem == nil ? Self.freshness : Self.pause) { return }
        isLoading = true
        defer { isLoading = false }
        asked = now()
        do {
            overview = try await load()
            problem = nil
        } catch {
            problem = error
            // Another person may sign in next.
            if case .failed = error {} else { overview = nil }
        }
    }

    public func dismissProblem() { problem = nil }
}
