import AppKit
import SwiftUI
import UnderlayCore

/// A grid of the installed apps, with a search field.
final class AppsPanel: PanelContent {
    static let isBuilt = true

    let view: NSView
    private let library: AppLibrary
    private let searchField = AppSearchField()
    private let watcher: AppFolderWatcher
    private var runningApps: NSKeyValueObservation?

    init(context: PanelContext) {
        let library = AppLibrary(scan: Self.scan, opener: context.isDemo ? .demo : .workspace, leave: context.showTranslucent)
        self.library = library
        watcher = AppFolderWatcher(folders: AppScanner.standardFolders, latency: 1) { library.rescan() }
        searchField.connect(to: library)
        let content = NSHostingView(rootView: AppsView(library: library, overlay: context.overlay, searchField: searchField))
        content.sizingOptions = [] // the window's size is the user's
        view = content
    }

    /// On a thread of its own, since a slow disk may keep it waiting.
    private static func scan() async -> [InstalledApp] {
        await withCheckedContinuation { done in
            DispatchQueue.global(qos: .userInitiated).async { done.resume(returning: AppScanner.standard.scan()) }
        }
    }

    // MARK: Showing

    func didShow() {
        library.rescan()
        watcher.start()
        // The launch notifications leave out apps without a Dock icon, such as those in the menu bar.
        runningApps = NSWorkspace.shared.observe(\.runningApplications, options: .initial) { [weak self] _, _ in
            Task { @MainActor in self?.updateRunning() }
        }
    }

    func didHide() { stopWatching() }
    func shutDown() { stopWatching() }

    private func stopWatching() {
        watcher.stop()
        runningApps = nil
    }

    private func updateRunning() {
        library.setRunning(Set(NSWorkspace.shared.runningApplications.flatMap { app in
            [app.bundleIdentifier, app.bundleURL?.path].compactMap { $0 }
        }))
    }

    // MARK: Keys

    func focus() { view.window?.makeFirstResponder(searchField) }

    func handleKey(_ event: NSEvent) -> Bool {
        let modifiers = Shortcut.Modifiers(event.modifierFlags)
        switch event.specialKey {
        case .upArrow? where modifiers.isEmpty:
            library.moveSelection(byRows: -1)
        case .downArrow? where modifiers.isEmpty:
            library.moveSelection(byRows: 1)
        case .carriageReturn? where modifiers.isEmpty, .enter? where modifiers.isEmpty:
            return library.openSelection()
        default:
            guard AppSearch.starts(with: event.characters ?? "", modifiers: modifiers) else { return false }
            focus()
            // Typing into the field, rather than setting its text, keeps other input methods working.
            searchField.currentEditor()?.keyDown(with: event)
        }
        return true
    }
}

extension AppLibrary {
    /// False if nothing is selected.
    @discardableResult
    func openSelection() -> Bool {
        guard let app = selectedApp else { return false }
        Task { await perform(.open, app) }
        return true
    }
}
