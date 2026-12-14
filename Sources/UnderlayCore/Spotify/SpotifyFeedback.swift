import Foundation
import Observation

/// The one line in which the panel says what it did and what went wrong.
@MainActor @Observable
public final class SpotifyFeedback {
    /// Goes away by itself.
    public private(set) var notice: String?
    /// Stays until it is dismissed or the same thing works.
    public private(set) var problem: String?

    /// True if `problem` is about showing something, so that the next successful reading ends it.
    @ObservationIgnored private var isAboutReading = false
    @ObservationIgnored private var fading: Task<Void, Never>?

    public init() {}

    public func say(_ text: String) {
        notice = text
        fading?.cancel()
        fading = Task {
            try? await Task.sleep(for: .seconds(3))
            if !Task.isCancelled { notice = nil }
        }
    }

    public func fail(_ error: any Error, whileReading: Bool = false) {
        guard !(error is CancellationError), (error as? URLError)?.code != .cancelled else { return }
        problem = (error as? SpotifyAppError).map(Self.message) ?? spotifyMessage(for: error)
        isAboutReading = whileReading
    }

    public func dismiss() { problem = nil }

    func readingWorked() { if isAboutReading { problem = nil } }

    private static func message(_ error: SpotifyAppError) -> String {
        switch error {
        case .notPermitted: "macOS doesn't let Underlay control Spotify. Allow it in System Settings → Privacy & Security → Automation."
        case .closed: "Spotify was closed."
        case .notAnswering: "Spotify isn't answering. Try again in a moment."
        case .nothingToPlay: "Spotify now runs in the background, but has nothing to go on with. Choose a song."
        case .refused(let code): "Spotify couldn't do that (\(code))."
        }
    }
}
