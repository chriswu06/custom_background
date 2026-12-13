import Foundation

public enum SpotifyAppStatus: Equatable, Sendable {
    case notInstalled, closed, running
}

public enum SpotifyAppError: Error, Equatable, Sendable {
    /// The user, or someone who manages the Mac, doesn't let Underlay control Spotify.
    case notPermitted
    case closed
    case notAnswering
    case refused(Int)
}

/// The Spotify app on this Mac. It needs no sign-in.
public protocol SpotifyAppControl: Sendable {
    func status() -> SpotifyAppStatus
    /// Nil if nothing is loaded in it. `known` is the song read last, so that only a new one is read in full.
    func playback(known: SpotifyItem?) async throws -> SpotifyPlayback?
    func perform(_ command: SpotifyCommand) async throws
}
