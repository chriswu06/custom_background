import AppKit
import SwiftUI
import UnderlayCore

/// The user's own VS Code in a web view, served by `code serve-web` on this Mac.
final class VSCodePanel: PanelContent {
    static let isBuilt = true

    let view: NSView
    private let model: VSCodeModel
    private var wasShown = false

    init(context: PanelContext) {
        model = context.isDemo ? .demo : .shared
        model.showTranslucent = context.showTranslucent
        let hosting = NSHostingView(rootView: VSCodeView(model: model, overlay: context.overlay))
        hosting.sizingOptions = []
        view = hosting
    }

    /// Only the editor takes keys. Agreeing to the terms with a stray Return would be wrong.
    let isForWriting = true

    /// A folder, from `code` in the Terminal panel.
    func reveal(_ item: String) { model.open(item) }

    func focus() {
        guard let webView = model.webView else { return }
        view.window?.makeFirstResponder(webView)
    }

    func didShow() {
        // Once by itself. After Cancel it waits for the user; VS Code may have been installed meanwhile.
        if !wasShown || model.server.phase == .missing { model.start() }
        wasShown = true
    }

    var runningWork: String? { model.runningWork }

    func shutDown() { model.shutDown() }

    static func settingsView(context: PanelContext) -> AnyView? {
        AnyView(VSCodeSettingsRows(model: context.isDemo ? .demo : .shared))
    }
}
