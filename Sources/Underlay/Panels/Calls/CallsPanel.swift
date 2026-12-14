import AppKit
import SwiftUI
import UnderlayCore

/// The calls that Phone and FaceTime remember on this Mac. Those apps also make the calls.
final class CallsPanel: PanelContent {
    static let isBuilt = true

    let view: NSView
    private let model: CallsModel
    private let contacts: ContactsBook
    private let search = CallsSearch()

    init(context: PanelContext) {
        contacts = ContactsBook.shared(isDemo: context.isDemo)
        let source: any CallsSource = context.isDemo ? DemoCalls(now: .now) : CallsFile()
        model = CallsModel(source: source) { url, title, kind in
            // The demo calls nobody.
            guard !context.isDemo else { return true }
            guard NSWorkspace.shared.open(url) else { return false }
            // FaceTime may ask before it calls, so it has to be in view until then.
            context.showTranslucent()
            CallMonitor.shared.follow(title, kind) { context.show(.calls) }
            return true
        }
        let hosting = NSHostingView(rootView: CallsView(model: model, contacts: contacts, search: search, context: context))
        hosting.sizingOptions = []
        view = hosting
    }

    func focus() { search.focusCount += 1 }

    func didShow() {
        contacts.refresh()
        model.run()
    }

    func didHide() { model.stop() }
    func shutDown() { model.stop() }
}

/// Goes up to put the keyboard into the search field.
@MainActor @Observable
final class CallsSearch { var focusCount = 0 }
