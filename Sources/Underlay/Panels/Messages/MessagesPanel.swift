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

    /// The view that takes the keyboard, once there is one.
    final class InputHolder { weak var view: NSTextView? }

    init(context: PanelContext) {
        let shared = SharedMessages.current(isDemo: context.isDemo)
        contacts = ContactsBook.shared(isDemo: context.isDemo)
        model = MessagesModel(source: shared.source, sender: shared.sender)
        let hosting = NSHostingView(rootView: MessagesView(model: model, contacts: contacts, input: input, context: context))
        hosting.sizingOptions = []
        view = hosting
    }

    func focus() {
        guard let input = input.view else { return }
        view.window?.makeFirstResponder(input)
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

    private static var instance: SharedMessages?

    private init(isDemo: Bool) {
        if isDemo {
            let demo = DemoMessages(now: .now)
            (source, sender) = (demo, demo)
        } else {
            (source, sender) = (MessagesFile(), MessagesApp())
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
