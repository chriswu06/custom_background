import Foundation
import Testing
@testable import UnderlayCore

/// The sign-in states the overlay shows before there is a calendar.
@MainActor @Suite struct AccountSessionTests {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent("underlay-\(UUID().uuidString)")
    let tokens = InMemoryRefreshTokenStore()
    let transport = FakeTransport()

    func makeSession(openURL: @escaping @Sendable (URL) async -> Void = { _ in }) -> AccountSession {
        AccountSession(configDirectory: directory, tokens: tokens, transport: transport,
                       geometry: WeekGeometry(calendar: .nyc), openURL: openURL)
    }

    func clientFile(_ data: Data) throws -> URL {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let url = directory.appendingPathComponent("download-\(UUID().uuidString).json")
        try data.write(to: url)
        return url
    }

    /// A browser that approves at once, or answers with `error`.
    static func browser(error: String? = nil) -> @Sendable (URL) async -> Void {
        { url in
            let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
            var callback = URLComponents(string: items.first { $0.name == "redirect_uri" }!.value!)!
            callback.queryItems = [items.first { $0.name == "state" }!,
                                   error.map { URLQueryItem(name: "error", value: $0) }
                                       ?? URLQueryItem(name: "code", value: "C")]
            let callbackURL = callback.url!
            Task.detached { _ = try? await URLSession.shared.data(from: callbackURL) }
        }
    }

    @Test func startsByAskingForTheClientFile() async {
        let session = makeSession()
        #expect(session.phase == .starting)
        await session.start()
        #expect(session.phase == .needsClient)
        #expect(session.message == nil)
    }

    @Test func choosingADesktopClientMovesOnToSignIn() async throws {
        let session = makeSession()
        await session.start()
        await session.chooseClient(try clientFile(Fixtures.desktopClientJSON))
        #expect(session.phase == .signedOut)
        // The choice is kept for the next launch.
        let relaunched = makeSession()
        await relaunched.start()
        #expect(relaunched.phase == .signedOut)
    }

    @Test func aWrongFileSaysWhyAndKeepsAsking() async throws {
        let session = makeSession()
        await session.start()
        await session.chooseClient(try clientFile(Fixtures.webClientJSON))
        #expect(session.phase == .needsClient)
        #expect(session.message == "This is a Web client. Create a Desktop app client in Google Cloud Console.")
        await session.chooseClient(try clientFile(Data("{}".utf8)))
        #expect(session.message == "This isn't a Google OAuth client file.")
    }

    @Test func aSavedTokenSignsInAtLaunch() async throws {
        try tokens.save("R0")
        let session = makeSession()
        await session.chooseClient(try clientFile(Fixtures.desktopClientJSON))
        #expect(session.store != nil)
    }

    @Test func approvingInTheBrowserBuildsTheStore() async throws {
        transport.enqueue(Fixtures.tokenJSON(access: "A1", refresh: "R1"))
        let session = makeSession(openURL: Self.browser())
        var stores: [CalendarStore?] = []
        session.onStoreChange = { stores.append($0) }
        await session.chooseClient(try clientFile(Fixtures.desktopClientJSON))
        await session.signIn()
        let store = try #require(session.store)
        #expect(try tokens.load() == "R1")
        #expect(stores.count == 1 && stores[0] === store)
    }

    @Test func denyingInTheBrowserShowsAMessageAndAllowsAnotherTry() async throws {
        let session = makeSession(openURL: Self.browser(error: "access_denied"))
        await session.chooseClient(try clientFile(Fixtures.desktopClientJSON))
        await session.signIn()
        #expect(session.phase == .signedOut)
        #expect(session.message == "Google didn't allow the sign-in (access_denied).")
    }

    @Test func cancellingTheWaitReturnsToSignInWithoutAnError() async throws {
        let session = makeSession()
        await session.chooseClient(try clientFile(Fixtures.desktopClientJSON))
        let attempt = Task { await session.signIn() }
        while session.phase != .waitingForBrowser { await Task.yield() }
        session.cancelSignIn()
        await attempt.value
        #expect(session.phase == .signedOut)
        #expect(session.message == nil)
    }

    @Test func signingOutDeletesTheTokenAndDropsTheStore() async throws {
        try tokens.save("R0")
        let session = makeSession()
        await session.chooseClient(try clientFile(Fixtures.desktopClientJSON))
        var stores: [CalendarStore?] = []
        session.onStoreChange = { stores.append($0) }
        await session.signOut()
        #expect(session.phase == .signedOut)
        #expect(try tokens.load() == nil)
        #expect(stores.count == 1 && stores[0] == nil)
    }

    @Test func anExpiredSignInReturnsToSignInWithAReason() async throws {
        try tokens.save("R0")
        transport.enqueue(status: 400, #"{"error":"invalid_grant"}"#)
        transport.enqueue(status: 400, #"{"error":"invalid_grant"}"#)
        let session = makeSession()
        await session.chooseClient(try clientFile(Fixtures.desktopClientJSON))
        await session.store?.refresh()
        #expect(session.phase == .signedOut)
        #expect(session.message == "Your Google sign-in expired. Sign in again.")
    }

    /// Google's page lets people leave a permission unticked. That must not cost them a working sign-in.
    @Test func aSignInWithoutTheCalendarPermissionIsRefused() async throws {
        transport.enqueue(Fixtures.tokenJSON(access: "A1", refresh: "R1", scope: "https://www.googleapis.com/auth/tasks"))
        let session = makeSession(openURL: Self.browser())
        await session.chooseClient(try clientFile(Fixtures.desktopClientJSON))
        await session.signIn()
        #expect(session.phase == .signedOut)
        #expect(session.message == "Underlay needs the Google Calendar permission. Sign in again and leave it ticked.")
        #expect(try tokens.load() == nil)
    }

    @Test func signingInAgainReplacesTheStore() async throws {
        try tokens.save("R0")
        let session = makeSession(openURL: Self.browser())
        await session.chooseClient(try clientFile(Fixtures.desktopClientJSON))
        let old = try #require(session.store)
        transport.enqueue(Fixtures.tokenJSON(access: "A2", refresh: "R2"))
        await session.signInAgain()
        #expect(session.phase == .signedIn)
        #expect(session.store != nil && session.store !== old)
        #expect(try tokens.load() == "R2")
        #expect(!session.isSigningInAgain)
    }

    @Test func givingUpOnSigningInAgainKeepsTheCalendar() async throws {
        try tokens.save("R0")
        let session = makeSession(openURL: Self.browser(error: "access_denied"))
        await session.chooseClient(try clientFile(Fixtures.desktopClientJSON))
        let old = session.store
        await session.signInAgain()
        #expect(session.phase == .signedIn)
        #expect(session.store === old)
        #expect(try tokens.load() == "R0")
        #expect(session.message == "Google didn't allow the sign-in (access_denied).")
    }
}
