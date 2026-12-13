import Foundation
import Observation

/// Searches while typing. One request finds all kinds, so looking at another kind costs nothing.
@MainActor @Observable
public final class SpotifySearch {
    /// Spotify's rules: never more than 20 in a set, then a link into its app.
    private static let most = 20

    public var text = "" { didSet { if query(text) != query(oldValue) { start() } } }
    public var kind = SpotifyKind.track
    public private(set) var isSearching = false
    public private(set) var failure: (any Error)?
    /// Nil until something was found or not found.
    public var results: SpotifyList? { found?[kind] }

    private var found: [SpotifyKind: SpotifyList]?
    @ObservationIgnored private let session: SpotifySession
    @ObservationIgnored private let sleep: @Sendable (Duration) async throws -> Void
    @ObservationIgnored private var task: Task<Void, Never>?

    public init(session: SpotifySession, sleep: @escaping @Sendable (Duration) async throws -> Void = { try await Task.sleep(for: $0) }) {
        self.session = session
        self.sleep = sleep
    }

    public func tryAgain() { start() }

    private func query(_ text: String) -> String { text.trimmingCharacters(in: .whitespacesAndNewlines) }

    private func start() {
        task?.cancel()
        failure = nil
        let query = query(text)
        guard !query.isEmpty else {
            (found, isSearching) = (nil, false)
            return
        }
        isSearching = true
        task = Task { [weak self, sleep] in
            do { try await sleep(.milliseconds(400)) } catch { return } // until the typing pauses
            await self?.search(query)
        }
    }

    private func search(_ query: String) async {
        guard !Task.isCancelled else { return }
        do {
            guard let service = session.service else { throw SpotifyError.signedOut }
            let pages = try await service.search(query, kinds: SpotifyKind.allCases, offset: 0)
            guard !Task.isCancelled else { return }
            found = Dictionary(uniqueKeysWithValues: SpotifyKind.allCases.map { kind in
                (kind, SpotifyList(limit: Self.most, first: pages[kind] ?? SpotifyPage()) { _, page in
                    try await service.search(query, kinds: [kind], offset: page * SpotifyClient.searchPageSize)[kind] ?? SpotifyPage()
                })
            })
        } catch {
            guard !Task.isCancelled else { return }
            session.handle(error)
            failure = error
            found = nil
        }
        isSearching = false
    }
}
