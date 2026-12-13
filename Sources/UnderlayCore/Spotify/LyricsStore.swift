import Foundation
import Observation

/// The lyrics of one song at a time. What was found stays in memory until Underlay quits.
@MainActor @Observable
public final class LyricsStore {
    public enum State: Equatable, Sendable {
        case idle, loading
        case timed(TimedLyrics)
        case plain([String])
        case instrumental, notFound
        /// A podcast has no lyrics to look for.
        case podcast
        case failed(String)
    }

    public private(set) var state = State.idle

    @ObservationIgnored private let client: LyricsClient
    @ObservationIgnored private let now: () -> Date
    @ObservationIgnored private var song: SpotifyItem?
    /// By URI; nil for a song without lyrics.
    @ObservationIgnored private var found: [String: Lyrics?] = [:]
    @ObservationIgnored private var lookup: Task<Void, Never>?

    public init(client: LyricsClient, now: @escaping () -> Date = Date.init) {
        self.client = client
        self.now = now
    }

    /// Looks for the lyrics of `song`, or stops looking if nil. Asking again for the same song does nothing.
    public func show(_ song: SpotifyItem?) {
        guard song?.uri != self.song?.uri else { return }
        self.song = song
        load()
    }

    public func tryAgain() { load() }

    private func load() {
        let previous = lookup
        previous?.cancel()
        lookup = nil
        guard let song else { return state = .idle }
        guard song.kind != .episode else { return state = .podcast }
        if let known = found[song.uri] { return state = Self.state(known) }
        guard !song.name.isEmpty, !song.artists.isEmpty else { return state = .notFound }
        state = .loading
        lookup = Task { [weak self, client] in
            await previous?.value // one request at a time
            do {
                let lyrics = try await client.lyrics(for: song)
                guard let self, !Task.isCancelled else { return }
                found[song.uri] = .some(lyrics)
                state = Self.state(lyrics)
            } catch {
                guard let self, !Task.isCancelled else { return }
                state = .failed(message(for: error))
            }
        }
    }

    private static func state(_ lyrics: Lyrics?) -> State {
        switch lyrics {
        case .timed(let lines): .timed(lines)
        case .plain(let lines): .plain(lines)
        case .instrumental: .instrumental
        case nil: .notFound
        }
    }

    private func message(for error: any Error) -> String {
        switch error {
        case LyricsError.busy(let until): "LRCLIB is busy. Try again \(SpotifyError.time(until, now: now()))."
        case LyricsError.http(let status): "LRCLIB answered with an error (\(status))."
        case let error as URLError where error.code == .notConnectedToInternet: "No internet connection."
        default: "Couldn't reach LRCLIB."
        }
    }
}
