import AppKit
import SwiftUI
import UnderlayCore

/// Texts, read from what Messages keeps on this Mac and sent through the Messages app.
final class MessagesPanel: PanelContent {
    static let isBuilt = true

    let view: NSView
    private let model: MessagesModel
    private let contacts: ContactsBook
    private let input = InputHolder()

    /// What takes the keyboard.
    @Observable
    final class InputHolder {
        @ObservationIgnored weak var view: NSTextView?
        /// Goes up when the search should have it.
        var searches = 0
    }

    init(context: PanelContext) {
        let shared = SharedMessages.current(isDemo: context.isDemo)
        contacts = ContactsBook.shared(isDemo: context.isDemo)
        model = MessagesModel(source: shared.source, sender: shared.sender, changer: shared.changer)
        let hosting = NSHostingView(rootView: MessagesView(model: model, contacts: contacts, input: input, context: context))
        hosting.sizingOptions = []
        view = hosting
    }

    let isForWriting = true

    /// The message, or the search while no conversation is open.
    func focus() {
        if let field = input.view, model.openID != nil { view.window?.makeFirstResponder(field) } else { input.searches += 1 }
    }

    func handleKey(_ event: NSEvent) -> Bool {
        guard Shortcut.Modifiers(event.modifierFlags).isEmpty else { return false }
        switch event.keyCode {
        case 126: model.move(-1)
        case 125: model.move(1)
        default: return false
        }
        return true
    }

    func didShow() {
        contacts.refresh()
        model.run()
    }

    func didHide() { model.stop() }
    func reveal(_ item: String) { model.open(item) }
    func isShowing(_ item: String) -> Bool { model.openID == item }
    var runningWork: String? { model.hasDrafts ? "A message you were writing hasn’t been sent." : nil }
    func shutDown() { model.stop() }

    static func follow(isOn: Bool, context: PanelContext) {
        if !isOn { SharedMessages.end() }
    }
}

/// What the panel and its alerts both use.
@MainActor
final class SharedMessages {
    let source: any MessagesSource
    let sender: any MessageSending
    let changer: any MessageChanging

    private static var instance: SharedMessages?

    private init(isDemo: Bool) {
        if isDemo {
            let demo = DemoMessages(now: .now)
            (source, sender, changer) = (demo, demo, demo)
        } else {
            (source, sender, changer) = (MessagesFile(), MessagesApp(), MessagesControl())
        }
    }

    static func current(isDemo: Bool) -> SharedMessages {
        if let instance { return instance }
        let shared = SharedMessages(isDemo: isDemo)
        instance = shared
        return shared
    }

    static func end() { instance = nil }
}
