import AppKit
import SwiftUI
import UnderlayCore

/// A chat with Claude and the Claude Code sessions on this Mac, both through the user's own `claude` command, and Claude Duet on the web.
final class ClaudePanel: PanelContent {
    static let isBuilt = true

    let view: NSView
    private let model: ClaudeModel

    init(context: PanelContext) {
        model = ClaudeModel(context: context)
        let hosting = NSHostingView(rootView: ClaudeView(model: model))
        hosting.sizingOptions = []
        view = hosting
    }

    func focus() { model.focus() }
    let isForWriting = true
    func didShow() { model.didShow() }
    func didHide() { model.didHide() }
    func reveal(_ item: String) { model.reveal(session: item) }
    func isShowing(_ item: String) -> Bool { model.isShowing(session: item) }
    var runningWork: String? { model.runningWork }
    func shutDown() { model.shutDown() }

    static func settingsView(context: PanelContext) -> AnyView? { AnyView(SiteSettingsView(model: context.isDemo ? .duetDemo : .duet)) }
}
