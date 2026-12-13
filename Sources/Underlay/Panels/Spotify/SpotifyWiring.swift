import AppKit
import UnderlayCore

/// Puts the panel's parts together, for real or with made-up music.
@MainActor
enum SpotifyWiring {
    private static let world = DemoSpotify()
    private static var sharedSession: SpotifySession?

    /// The settings window and the panel use the same one.
    static func session(_ context: PanelContext) -> SpotifySession {
        if let sharedSession { return sharedSession }
        let session = context.isDemo ? demoSession() : SpotifySession(defaults: .standard) { clientID in
            .live(clientID: clientID, tokens: KeychainRefreshTokenStore(service: "local.underlay.spotify-oauth"), transport: URLSession.underlay,
                  openURL: { url in await MainActor.run { open(url, context) } })
        }
        sharedSession = session
        return session
    }

    /// With settings of its own, so that the user's stay as they are.
    private static func demoSession() -> SpotifySession {
        let name = "local.underlay.spotify-demo"
        let defaults = UserDefaults(suiteName: name) ?? .standard
        defaults.removePersistentDomain(forName: name)
        defaults.register(defaults: ["spotify.clientID": String(repeating: "0", count: 32)])
        return SpotifySession(defaults: defaults) { _ in .demo(world) }
    }

    static func model(_ context: PanelContext) -> SpotifyModel {
        let session = session(context), feedback = SpotifyFeedback()
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0.1.0"
        let lyrics = LyricsClient(transport: context.isDemo ? DemoLyrics() : URLSession.underlay, version: version)
        return SpotifyModel(
            session: session, feedback: feedback,
            player: SpotifyPlayer(app: context.isDemo ? world.app : LocalSpotify(), session: session, feedback: feedback),
            library: SpotifyLibrary(session: session), search: SpotifySearch(session: session), lyrics: LyricsStore(client: lyrics),
            outside: context.isDemo ? demoOutside(context, feedback) : outside(context))
    }

    private static func outside(_ context: PanelContext) -> SpotifyOutside {
        SpotifyOutside(openInSpotify: { address in if let url = URL(string: address) { open(url, context) } },
                       launchSpotify: LocalSpotify.launch, openSettings: { context.openSettings(.spotify) }, openPage: { open($0, context) })
    }

    private static func demoOutside(_ context: PanelContext, _ feedback: SpotifyFeedback) -> SpotifyOutside {
        SpotifyOutside(openInSpotify: { _ in feedback.say("The demo doesn't open Spotify.") }, launchSpotify: { world.app.setStatus(.running) },
                       openSettings: { context.openSettings(.spotify) }, openPage: { _ in feedback.say("The demo doesn't open other apps.") })
    }

    /// Front would cover what opens.
    private static func open(_ url: URL, _ context: PanelContext) {
        NSWorkspace.shared.open(url)
        context.showTranslucent()
    }
}
