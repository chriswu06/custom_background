import Foundation
import Observation

/// One Spotify account: how to sign in to it and out of it, and the service it gives access to.
public struct SpotifyAccount: Sendable {
    let service: any SpotifyService
    let isSignedIn: @Sendable () async -> Bool
    let signIn: @Sendable () async throws -> Void
    let signOut: @Sendable () async throws -> Void

    public static func live(clientID: String, tokens: any RefreshTokenStore, transport: any HTTPTransport,
                            openURL: @escaping @Sendable (URL) async -> Void) -> SpotifyAccount {
        let auth = SpotifyAuth(clientID: clientID, store: tokens, transport: transport)
        return SpotifyAccount(service: SpotifyClient(auth: auth, transport: transport), isSignedIn: { await auth.isSignedIn },
                              signIn: { try await auth.signIn(openURL: openURL) }, signOut: { try await auth.signOut() })
    }
}

/// The panel's settings and its sign-in, shared with the settings window.
@MainActor @Observable
public final class SpotifySession {
    public enum Phase: Equatable, Sendable {
        /// Not asked yet whether there is a sign-in from before.
        case starting
        /// The user has not given a client ID.
        case noClient
        case signedOut, waitingForBrowser, signedIn
    }

    private enum Key {
        static let clientID = "spotify.clientID"
        static let lyrics = "spotify.lyrics"
    }

    public private(set) var phase = Phase.starting
    /// Why there is no sign-in any more, or why it didn't work.
    public private(set) var message: String?
    /// Who is signed in; nil until Spotify has answered.
    public private(set) var profile: SpotifyProfile?

    /// Of the user's own app on Spotify's developer site. Change it only while signed out.
    public var clientID: String {
        didSet {
            let trimmed = clientID.trimmingCharacters(in: .whitespacesAndNewlines)
            if clientID != trimmed { clientID = trimmed }
            guard trimmed != oldValue else { return }
            defaults.set(trimmed, forKey: Key.clientID)
            attempt?.cancel()
            account = Self.isClientID(trimmed) ? makeAccount(trimmed) : nil
            phase = account == nil ? .noClient : .signedOut
            message = nil
        }
    }

    public var showsLyrics: Bool { didSet { defaults.set(showsLyrics, forKey: Key.lyrics) } }

    /// Nil unless signed in.
    public var service: (any SpotifyService)? { phase == .signedIn ? account?.service : nil }

    private var account: SpotifyAccount?
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let makeAccount: (String) -> SpotifyAccount
    @ObservationIgnored private var attempt: Task<Void, any Error>?

    public init(defaults: UserDefaults, makeAccount: @escaping (_ clientID: String) -> SpotifyAccount) {
        self.defaults = defaults
        self.makeAccount = makeAccount
        clientID = defaults.string(forKey: Key.clientID) ?? ""
        showsLyrics = defaults.object(forKey: Key.lyrics) as? Bool ?? true
        account = Self.isClientID(clientID) ? makeAccount(clientID) : nil
    }

    /// 32 hexadecimal digits.
    public static func isClientID(_ text: String) -> Bool { text.count == 32 && text.allSatisfy(\.isHexDigit) }

    /// Picks up the sign-in of the last launch.
    public func start() async {
        guard phase == .starting else { return }
        guard let account else { return phase = .noClient }
        let isSignedIn = await account.isSignedIn()
        guard phase == .starting else { return }
        if isSignedIn { enter(account) } else { phase = .signedOut }
    }

    /// Opens Spotify's page in the browser and waits for the answer.
    public func signIn() async {
        guard let account, phase == .signedOut else { return }
        phase = .waitingForBrowser
        message = nil
        let task = Task { try await account.signIn() }
        attempt = task
        defer { if attempt == task { attempt = nil } }
        do {
            try await task.value
            if phase == .waitingForBrowser { enter(account) }
        } catch {
            guard phase == .waitingForBrowser else { return }
            phase = .signedOut
            if !task.isCancelled { message = Self.message(for: error) }
        }
    }

    public func cancelSignIn() { attempt?.cancel() }

    public func signOut() async {
        guard let account, phase == .signedIn else { return }
        var problem: String?
        do { try await account.signOut() } catch { problem = Self.message(for: error) }
        leave(problem)
    }

    /// Every failed request comes by here, in case the sign-in ended.
    public func handle(_ error: any Error) {
        guard phase == .signedIn, error as? SpotifyError == .signedOut else { return }
        leave("Your Spotify sign-in ended. Spotify asks for a new one every six months.")
    }

    /// Asks who is signed in, unless that is known. Only the owner of a playlist can change it.
    public func loadProfile() async {
        guard profile == nil, let service else { return }
        do {
            let profile = try await service.profile()
            if phase == .signedIn { self.profile = profile }
        } catch {
            handle(error)
        }
    }

    private func enter(_ account: SpotifyAccount) {
        phase = .signedIn
        message = nil
        Task { await loadProfile() }
    }

    private func leave(_ message: String?) {
        profile = nil
        phase = .signedOut
        self.message = message
    }

    private static func message(for error: any Error) -> String {
        switch error {
        case LoopbackError.denied("access_denied"): "Spotify says you didn't allow it."
        case LoopbackError.denied(let reason): "Spotify refused the sign-in (\(reason))."
        case LoopbackError.timedOut: "The browser didn't answer in time."
        case LoopbackError.stateMismatch: "The answer didn't match this sign-in, so it was ignored."
        case let error as KeychainError: "The Keychain refused (\(error.status))."
        case SpotifyError.signedOut: "Spotify didn't accept the sign-in. Try again."
        default: spotifyMessage(for: error)
        }
    }
}
