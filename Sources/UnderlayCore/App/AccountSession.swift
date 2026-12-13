import Foundation
import Observation
import Security

/// Takes the user from first launch to a signed-in calendar: client file, browser sign-in, store.
@MainActor @Observable
public final class AccountSession {
    public enum Phase: Equatable {
        case starting
        case needsClient
        case signedOut
        case waitingForBrowser
        case signedIn
    }

    public private(set) var phase = Phase.starting
    /// Why the last step failed, for display.
    public private(set) var message: String?
    /// True while the browser is open for `signInAgain`.
    public private(set) var isSigningInAgain = false
    /// The signed-in account's calendar; nil in every phase but `signedIn`.
    public private(set) var store: CalendarStore?

    /// Called with the new store after signing in and with nil after signing out.
    @ObservationIgnored public var onStoreChange: ((CalendarStore?) -> Void)?

    @ObservationIgnored private let configDirectory: URL
    @ObservationIgnored private let tokens: any RefreshTokenStore
    @ObservationIgnored private let transport: any HTTPTransport
    /// For the next sign-in's store; a signed-in store is told separately.
    @ObservationIgnored public var geometry: WeekGeometry
    @ObservationIgnored private let openURL: @Sendable (URL) async -> Void
    @ObservationIgnored private var account: (config: OAuthClientConfig, auth: AuthSession)?
    @ObservationIgnored private var attempt: Task<Void, any Error>?

    public init(configDirectory: URL, tokens: any RefreshTokenStore, transport: any HTTPTransport,
                geometry: WeekGeometry, openURL: @escaping @Sendable (URL) async -> Void) {
        self.configDirectory = configDirectory
        self.tokens = tokens
        self.transport = transport
        self.geometry = geometry
        self.openURL = openURL
    }

    /// Picks up where the last launch left off.
    public func start() async {
        do {
            guard let config = try ClientConfigStore.load(from: configDirectory) else {
                phase = .needsClient
                return
            }
            await use(config)
        } catch {
            phase = .needsClient
            message = Self.message(for: error)
        }
    }

    /// Copies the OAuth client file the user downloaded from Google Cloud and starts using it.
    public func chooseClient(_ file: URL) async {
        do {
            await use(try ClientConfigStore.importConfig(from: file, into: configDirectory))
        } catch {
            if account == nil { phase = .needsClient }
            message = Self.message(for: error)
        }
    }

    /// Opens Google's consent page and waits for the answer.
    public func signIn() async {
        guard let account, phase == .signedOut else { return }
        phase = .waitingForBrowser
        if await askInBrowser(account) { finishSignIn(account.auth) } else { phase = .signedOut }
    }

    /// Asks for Google's permissions once more, for a sign-in from before the app needed one of them.
    /// The calendar stays as it is until Google has agreed.
    public func signInAgain() async {
        guard let account, phase == .signedIn, attempt == nil else { return }
        isSigningInAgain = true
        if await askInBrowser(account), phase == .signedIn { finishSignIn(account.auth) }
        isSigningInAgain = false
    }

    /// True once Google has agreed. Otherwise `message` says why, unless the user cancelled.
    private func askInBrowser(_ account: (config: OAuthClientConfig, auth: AuthSession)) async -> Bool {
        message = nil
        let openURL = openURL
        let task = Task {
            try await SignInFlow.run(session: account.auth, config: account.config, openURL: openURL)
        }
        attempt = task
        defer { attempt = nil }
        do {
            try await task.value
            return true
        } catch {
            if !task.isCancelled { message = Self.message(for: error) }
            return false
        }
    }

    public func cancelSignIn() {
        attempt?.cancel()
    }

    /// Forgets the account on this Mac. The client file stays, so signing in again is one click.
    public func signOut() async {
        guard let account, phase == .signedIn else { return }
        attempt?.cancel() // or signing in again would save a new token afterwards
        do {
            try await account.auth.signOut()
            leave(message: nil)
        } catch {
            leave(message: Self.message(for: error))
        }
    }

    private func use(_ config: OAuthClientConfig) async {
        let auth = AuthSession(config: config, store: tokens, transport: transport)
        account = (config, auth)
        message = nil
        if await auth.isSignedIn {
            finishSignIn(auth)
        } else {
            phase = .signedOut
        }
    }

    private func finishSignIn(_ auth: AuthSession) {
        let tasks = TaskStore(service: GoogleTasksClient(auth: auth, transport: transport), geometry: geometry)
        let store = CalendarStore(service: GoogleCalendarClient(auth: auth, transport: transport), geometry: geometry,
                                  tasks: tasks)
        store.onSignedOut = { [weak self] in self?.leave(message: "Your Google sign-in expired. Sign in again.") }
        self.store = store
        phase = .signedIn
        onStoreChange?(store)
    }

    private func leave(message: String?) {
        guard phase == .signedIn else { return }
        store = nil
        phase = .signedOut
        self.message = message
        onStoreChange?(nil)
    }

    private static func message(for error: any Error) -> String {
        switch error {
        case ClientConfigError.notDesktopClient:
            "This is a Web client. Create a Desktop app client in Google Cloud Console."
        case ClientConfigError.malformed:
            "This isn't a Google OAuth client file."
        case LoopbackError.denied(let reason):
            "Google didn't allow the sign-in (\(reason))."
        case LoopbackError.timedOut:
            "The browser didn't answer in time."
        case LoopbackError.stateMismatch:
            "The answer didn't match this sign-in, so it was ignored."
        case AuthError.calendarNotAllowed:
            "Underlay needs the Google Calendar permission. Sign in again and leave it ticked."
        case AuthError.http(_, let detail):
            "Google refused the sign-in: \(detail)"
        case AuthError.invalidGrant, AuthError.signedOut:
            "Google didn't accept the sign-in."
        case let error as KeychainError:
            "The Keychain refused: \(SecCopyErrorMessageString(error.status, nil) as String? ?? "error \(error.status)")"
        default:
            error.localizedDescription
        }
    }
}
