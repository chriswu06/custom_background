import Foundation

/// The sessions of Claude Code on this Mac, asked for every few seconds while they are on screen.
@MainActor @Observable
public final class ClaudeSessionList {
    /// Runs `claude` with these arguments and returns its output.
    public typealias Run = @Sendable ([String]) async throws -> Data

    /// Nil until it is known.
    public private(set) var sessions: [ClaudeSession]?
    public private(set) var problem: String?
    /// Asked to stop, and still there.
    public private(set) var stopping: Set<String> = []

    @ObservationIgnored private let run: Run
    @ObservationIgnored private let interval: Duration
    @ObservationIgnored private let hiddenFolder: String
    @ObservationIgnored private var polling: Task<Void, Never>?

    /// Sessions in `hiddenFolder` are left out: Underlay's own chat is one.
    public init(hiding hiddenFolder: URL, interval: Duration = .seconds(5), run: @escaping Run) {
        self.hiddenFolder = Self.path(hiddenFolder)
        self.interval = interval
        self.run = run
    }

    public func startPolling() {
        guard polling == nil else { return }
        polling = Task { [weak self, interval] in
            while !Task.isCancelled {
                await self?.refresh()
                try? await Task.sleep(for: interval)
            }
        }
    }

    public func stopPolling() {
        polling?.cancel()
        polling = nil
    }

    public func refresh() async {
        do {
            let data = try await run(ClaudeCommand.list)
            let all = try ClaudeSession.list(from: data)
            // Setting it redraws the list, even to the same.
            let visible = all.filter { $0.folder.map(Self.path) != hiddenFolder }
            if visible != sessions { sessions = visible }
            if problem != nil { problem = nil }
        } catch is CancellationError {
        } catch {
            problem = "The sessions couldn't be listed. " + Self.reason(error)
        }
    }

    /// Ends a background session. Claude Code keeps its conversation.
    public func stop(_ session: ClaudeSession) async {
        guard let id = session.shortID, stopping.insert(session.id).inserted else { return }
        defer { stopping.remove(session.id) }
        do {
            _ = try await run(ClaudeCommand.stop(id))
            await refresh()
        } catch {
            problem = "“\(session.name)” couldn't be stopped. " + Self.reason(error)
        }
    }

    private static func reason(_ error: any Error) -> String {
        error is CocoaError ? "Claude Code answered in a form Underlay doesn't know." : error.localizedDescription
    }

    /// As the system names it, which is what Claude Code reports: `/private/tmp`, not `/tmp`.
    private static func path(_ folder: URL) -> String {
        let path = folder.standardizedFileURL.path
        guard let resolved = realpath(path, nil) else { return path }
        defer { free(resolved) }
        return String(cString: resolved)
    }
}
