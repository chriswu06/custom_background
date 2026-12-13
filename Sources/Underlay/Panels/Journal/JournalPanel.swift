import AppKit
import SwiftUI
import UnderlayCore

/// One entry for each day, beside what the calendar has for it.
final class JournalPanel: PanelContent {
    static let isBuilt = true

    let view: NSView
    private let store: JournalStore
    private let editor = JournalEditorLink()
    private var observers: [any NSObjectProtocol] = []

    init(context: PanelContext) {
        store = SharedJournal.store(isDemo: context.isDemo)
        let host = NSHostingView(rootView: JournalView(store: store, editor: editor, context: context))
        host.sizingOptions = []
        view = host
        for name in [Notification.Name.NSCalendarDayChanged, .NSSystemTimeZoneDidChange] {
            observers.append(NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak store] _ in
                MainActor.assumeIsolated { store?.checkDate() }
            })
        }
    }

    func focus() { editor.focus() }
    let isForWriting = true

    func didShow() { store.appear() }

    func didHide() { store.disappear() }

    /// Tries once more first: what can be saved is nothing to ask about.
    var runningWork: String? {
        store.saveNow()
        return switch store.unsaved.count {
        case 0: nil
        case 1: "1 journal entry couldn't be saved yet."
        case let count: "\(count) journal entries couldn't be saved yet."
        }
    }

    func shutDown() {
        observers.forEach(NotificationCenter.default.removeObserver)
        SharedJournal.end()
    }

    static func settingsView(context: PanelContext) -> AnyView? {
        AnyView(JournalSettings(context: context))
    }
}

/// The one store, and where its files are.
@MainActor
enum SharedJournal {
    private static var current: JournalStore?
    private static var demoFolder: JournalFolder?

    static func store(isDemo: Bool) -> JournalStore {
        if let current { return current }
        let store = JournalStore(folder: folder(isDemo: isDemo), trash: { url in
            if isDemo {
                try FileManager.default.removeItem(at: url) // made up, so nothing for the user's Trash
            } else {
                try FileManager.default.trashItem(at: url, resultingItemURL: nil)
            }
        })
        store.start()
        current = store
        return store
    }

    static func folder(isDemo: Bool) -> JournalFolder {
        guard isDemo else { return .standard }
        if let demoFolder { return demoFolder }
        let path = FileManager.default.temporaryDirectory.appending(path: "Underlay-demo-journal-\(UUID().uuidString)")
            .path(percentEncoded: false)
        try? JournalDemo.make(in: path, today: JournalDay(Date(), in: .current))
        let folder = JournalFolder(path: path)
        demoFolder = folder
        return folder
    }

    /// Saves what is being typed and stops following the files.
    static func end() {
        current?.shutDown()
        current = nil
        if let demoFolder { try? FileManager.default.removeItem(atPath: demoFolder.path) }
        demoFolder = nil
    }

    /// Leaves Front, which would cover the Finder's window.
    static func showInFinder(_ place: URL?, context: PanelContext) {
        guard let place else { return NSSound.beep() }
        if context.isDemo { return print("Demo: would show \(place.lastPathComponent) in Finder") }
        NSWorkspace.shared.activateFileViewerSelecting([place])
        context.showTranslucent()
    }
}
