import AppKit
import SwiftUI
import UnderlayCore

/// A player with a click wheel for Spotify.
final class SpotifyPanel: PanelContent {
    static let isBuilt = true

    let view: NSView
    private let model: SpotifyModel
    private var watcher: LocalSpotify.Watcher?

    init(context: PanelContext) {
        let model = SpotifyWiring.model(context)
        self.model = model
        let hosting = NSHostingView(rootView: SpotifyView(model: model, overlay: context.overlay, artwork: ArtworkStore()))
        hosting.sizingOptions = []
        view = hosting
        if !context.isDemo { watcher = LocalSpotify.Watcher { Task { await model.player.refresh() } } }
    }

    func didShow() {
        model.settingsChanged()
        model.didShow()
    }

    func didHide() { model.didHide() }

    func shutDown() {
        model.didHide()
        watcher?.stop()
    }

    func handleKey(_ event: NSEvent) -> Bool {
        guard event.modifierFlags.isDisjoint(with: [.command, .option, .control]), let key = Self.key(event) else { return false }
        if event.isARepeat, key != .up, key != .down { return true }
        return model.handle(key)
    }

    private static func key(_ event: NSEvent) -> SpotifyKey? {
        switch event.keyCode {
        case 126: return .up
        case 125: return .down
        case 36, 76: return .select
        case 53: return .back
        case 49: return .space
        default:
            guard let text = event.characters, let first = text.first, first.isLetter || first.isNumber else { return nil }
            return .letter(text)
        }
    }

    static func settingsView(context: PanelContext) -> AnyView? {
        AnyView(SpotifySettingsView(session: SpotifyWiring.session(context)))
    }
}
