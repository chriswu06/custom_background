import AppKit
import SwiftUI
import UnderlayCore

/// Pinned and recent files, and a search by name.
final class FilesPanel: PanelContent {
    static let isBuilt = true

    let view: NSView
    private let model: FilesModel
    private let searchField = AppSearchField()

    init(context: PanelContext) {
        let model = context.isDemo ? Self.demo(context) : Self.real(context)
        self.model = model
        searchField.connect(to: model, label: "Search files by name")
        let hosting = NSHostingView(rootView: FilesView(model: model, context: context, searchField: searchField))
        hosting.sizingOptions = []
        view = hosting
    }

    private static func real(_ context: PanelContext) -> FilesModel {
        let home = URL.homeDirectory.path(percentEncoded: false).trimmingSuffix("/")
        return FilesModel(index: SpotlightIndex(home: home), defaults: .standard, home: home, locate: locate, bookmark: { try? $0.bookmarkData(options: .minimalBookmark) },
                   exists: FileManager.default.fileExists(atPath:), perform: perform, leave: context.showTranslucent)
    }

    private static func demo(_ context: PanelContext) -> FilesModel {
        let model = FilesModel(index: DemoFileIndex(), defaults: nil, home: DemoFileIndex.home, locate: \.path, exists: { _ in true },
                               perform: { _, _ in throw CocoaError(.fileNoSuchFile) }, leave: {})
        Task {
            await model.reload()
            model.pin([URL(filePath: DemoFileIndex.home + "/Studio/website"), URL(filePath: DemoFileIndex.home + "/Documents/Budget 2026.numbers")])
        }
        return model
    }

    /// Where the pinned file is, also after it was moved. It may be on a disk that isn't there, which is no reason to ask for it.
    private static func locate(_ pin: FilePin) -> String {
        if FileManager.default.fileExists(atPath: pin.path) { return pin.path }
        var isStale = false
        let url = pin.bookmark.flatMap { try? URL(resolvingBookmarkData: $0, options: [.withoutUI, .withoutMounting], bookmarkDataIsStale: &isStale) }
        return url.map { $0.path(percentEncoded: false).trimmingSuffix("/") } ?? pin.path
    }

    private static func perform(_ action: FileAction, _ item: FileItem) async throws {
        guard FileManager.default.fileExists(atPath: item.path) else { throw AppOpenError.missing }
        switch action {
        case .reveal: NSWorkspace.shared.activateFileViewerSelecting([item.url])
        case .open:
            try await withCheckedThrowingContinuation { (done: CheckedContinuation<Void, any Error>) in
                NSWorkspace.shared.open(item.url, configuration: .init()) { _, error in
                    if let error {
                        done.resume(throwing: AppOpenError.refused((error as NSError).localizedFailureReason))
                    } else {
                        done.resume()
                    }
                }
            }
        }
    }

    func didShow() { Task { await model.reload() } }

    func focus() { view.window?.makeFirstResponder(searchField) }

    func handleKey(_ event: NSEvent) -> Bool {
        guard Shortcut.Modifiers(event.modifierFlags).isEmpty else { return false }
        switch event.specialKey {
        case .upArrow?: model.moveSelection(byRows: -1)
        case .downArrow?: model.moveSelection(byRows: 1)
        case .carriageReturn?, .enter?: return model.openSelection()
        default: return false // the host puts letters into the field
        }
        return true
    }
}

extension FilesModel: SearchedList {}

private extension String {
    func trimmingSuffix(_ suffix: String) -> String { hasSuffix(suffix) && count > suffix.count ? String(dropLast(suffix.count)) : self }
}
