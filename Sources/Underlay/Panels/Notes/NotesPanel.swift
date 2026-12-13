import AppKit
import SwiftUI
import UnderlayCore

/// General notes, and notes about lines of code in the user's projects.
final class NotesPanel: PanelContent {
    static let isBuilt = true

    let view: NSView
    private let store: NotesStore
    private let state = NotesViewState()

    init(context: PanelContext) {
        store = SharedNotes.store(isDemo: context.isDemo)
        let host = NSHostingView(rootView: NotesView(store: store, state: state, overlay: context.overlay,
                                                     showTranslucent: context.showTranslucent))
        host.sizingOptions = []
        view = host
        state.endTyping = { [weak host] in host?.window?.makeFirstResponder(nil) }
    }

    func focus() { state.searchRequests += 1 }

    func handleKey(_ event: NSEvent) -> Bool {
        guard event.modifierFlags.intersection([.command, .option, .control, .shift]) == .command,
              event.charactersIgnoringModifiers?.lowercased() == "n" else { return false }
        state.startNewNote(in: store)
        return true
    }

    /// Changes are noticed while hidden too, but not on every network disk.
    func didShow() { Task { await store.reload() } }

    func didHide() { store.finishAll() }

    func shutDown() { SharedNotes.end() }

    static func settingsView(context: PanelContext) -> AnyView? {
        AnyView(NotesSettings(store: SharedNotes.store(isDemo: context.isDemo)))
    }
}

@MainActor @Observable
final class NotesViewState {
    var list = NotesList.general
    var showsCompleted = false
    /// Goes up when the search field should get the keyboard.
    var searchRequests = 0
    @ObservationIgnored var endTyping: () -> Void = {}

    func startNewNote(in store: NotesStore) {
        if list == .general { store.startNewNote() } else { store.startNewCodingNote() }
    }
}

/// The one store that the panel and its settings use.
@MainActor
enum SharedNotes {
    private static var current: NotesStore?
    private static var demoFolder: URL?

    static func store(isDemo: Bool) -> NotesStore {
        if let current { return current }
        let store = isDemo ? demoStore() : NotesStore(files: .standard, drafts: DefaultsNotesDrafts(), openInEditor: openInVSCode)
        store.start()
        current = store
        return store
    }

    /// Saves what is being typed and stops following the files.
    static func end() {
        current?.shutDown()
        current = nil
        if let demoFolder { try? FileManager.default.removeItem(at: demoFolder) }
        demoFolder = nil
    }

    private static func openInVSCode(_ path: String, _ line: Int) throws(NotesOpenError) {
        guard VSCodeApp.command != nil else { throw .noVSCode }
        do {
            try VSCodeApp.open(file: URL(filePath: path, directoryHint: .notDirectory), line: line)
        } catch {
            throw .failed(error.localizedDescription)
        }
    }

    /// Works on files of its own, and only says what it would open.
    private static func demoStore() -> NotesStore {
        let folder = FileManager.default.temporaryDirectory.appending(path: "Underlay-demo-notes-\(UUID().uuidString)")
        demoFolder = folder
        let path = folder.path(percentEncoded: false)
        let files = (try? NotesDemo.make(in: path, now: Date())) ?? NotesFiles(folder: path)
        return NotesStore(files: files, drafts: MemoryNotesDrafts(), allowedFolder: path,
                          openInEditor: { path, line in print("Demo: would open \(path):\(line)") })
    }
}
