import Foundation
import Observation

public enum FileAction: Sendable { case open, reveal }

/// Knows the user's files by name, without opening them.
@MainActor
public protocol FileIndex: AnyObject {
    func recents(since: Date) async -> [FileItem]
    /// What has all these words in its name, in no order. `usedOnly` leaves out what was never opened, which is much faster.
    func find(_ words: [String], usedOnly: Bool) async -> [FileItem]
}

/// A pinned file, which is found again after it was moved.
public struct FilePin: Codable, Equatable, Sendable {
    public var path: String
    public var bookmark: Data?

    public init(path: String, bookmark: Data? = nil) {
        self.path = path
        self.bookmark = bookmark
    }
}

/// The pinned and recent files, and the search for others.
@MainActor @Observable
public final class FilesModel {
    private static let key = "pinnedFiles"
    private static let days = 30.0, recentLimit = 60, resultLimit = 100

    public private(set) var pinned: [FileItem] = []
    /// Without the pinned ones.
    public private(set) var recents: [FileItem] = []
    private var results: [FileItem] = []
    /// False until the first list is there.
    public private(set) var hasLoaded = false
    /// True from the first letters until the list for them is there.
    public private(set) var isSearching = false
    public private(set) var problem: String?
    public private(set) var selection: FileItem.ID?

    public var query = "" {
        didSet { if query != oldValue { search() } }
    }

    private var pins: [FilePin] = []
    private var missing: Set<FileItem.ID> = []

    @ObservationIgnored public let home: String
    @ObservationIgnored private let index: any FileIndex
    @ObservationIgnored private let defaults: UserDefaults?
    @ObservationIgnored private let locate: (FilePin) -> String
    @ObservationIgnored private let bookmark: (URL) -> Data?
    @ObservationIgnored private let exists: (String) -> Bool
    @ObservationIgnored private let act: @MainActor (FileAction, FileItem) async throws -> Void
    @ObservationIgnored private let leave: () -> Void
    @ObservationIgnored private(set) var searching: Task<Void, Never>?

    /// - Parameters:
    ///   - defaults: Nil for the demo, which saves nothing.
    ///   - locate: Where a pinned file is now.
    ///   - leave: Leaves Front, so that what was opened is in view.
    public init(index: any FileIndex, defaults: UserDefaults?, home: String, locate: @escaping (FilePin) -> String,
                bookmark: @escaping (URL) -> Data? = { _ in nil }, exists: @escaping (String) -> Bool,
                perform: @escaping @MainActor (FileAction, FileItem) async throws -> Void, leave: @escaping () -> Void) {
        self.index = index
        self.defaults = defaults
        self.home = home
        self.locate = locate
        self.bookmark = bookmark
        self.exists = exists
        act = perform
        self.leave = leave
        pins = defaults?.data(forKey: Self.key).flatMap { try? JSONDecoder().decode([FilePin].self, from: $0) } ?? []
        updatePinned()
    }

    // MARK: The list

    /// The pinned and recent files, or what was found.
    public var shown: [FileItem] { hasQuery ? results : pinned + recents }
    public var hasQuery: Bool { !query.allSatisfy(\.isWhitespace) }

    public func reload() async {
        updatePinned()
        let found = await index.recents(since: .now - Self.days * 86_400)
        recents = Self.latestFirst(found.filter(isListed).filter { !isPinned($0) }, Self.recentLimit)
        hasLoaded = true
        if selectedItem == nil { selection = nil }
    }

    private func isListed(_ item: FileItem) -> Bool { FileRules.isListed(item.path, home: home) }

    private static func latestFirst(_ items: [FileItem], _ limit: Int) -> [FileItem] {
        Array(items.sorted { ($0.lastUsed ?? .distantPast, $1.name) > ($1.lastUsed ?? .distantPast, $0.name) }.prefix(limit))
    }

    private func search() {
        searching?.cancel()
        problem = nil
        let words = FileRules.words(in: query)
        guard !words.isEmpty else {
            (results, selection, isSearching) = ([], nil, false)
            return
        }
        isSearching = true
        let query = query
        searching = Task {
            // While typing goes on there is no point in looking.
            try? await Task.sleep(for: .milliseconds(120))
            guard !Task.isCancelled else { return }
            // What was opened before is there at once, and is what is looked for most of the time.
            let used = await index.find(words, usedOnly: true)
            guard !Task.isCancelled else { return }
            show(used, for: query)
            // With a common word this one is cut short, and may lack some of the others.
            let all = await index.find(words, usedOnly: false), ids = Set(used.map(\.id))
            guard !Task.isCancelled else { return }
            show(used + all.filter { !ids.contains($0.id) }, for: query)
            isSearching = false
        }
    }

    private func show(_ found: [FileItem], for query: String) {
        let candidates = Self.latestFirst(found.filter(isListed), .max)
        let best = AppSearch.results(for: query, in: candidates, name: \.name), ids = Set(best.map(\.id))
        // The first one, unless the user went to another one meanwhile.
        let chosen = selection == results.first?.id ? nil : selection
        results = Array((best + candidates.filter { !ids.contains($0.id) }).prefix(Self.resultLimit))
        selection = results.contains { $0.id == chosen } ? chosen : results.first?.id
    }

    // MARK: Selection

    public var selectedItem: FileItem? { shown.first { $0.id == selection } }

    /// Without a selection this selects the first file.
    public func moveSelection(byRows rows: Int) {
        let shown = shown
        guard let index = shown.firstIndex(where: { $0.id == selection }) else {
            selection = shown.first?.id
            return
        }
        selection = shown[min(max(index + rows, 0), shown.count - 1)].id
    }

    // MARK: Pins

    public func isPinned(_ item: FileItem) -> Bool { pinned.contains { $0.id == item.id } }

    /// Whether a pinned file can't be found, for example because its disk isn't there.
    public func isMissing(_ item: FileItem) -> Bool { missing.contains(item.id) }

    public func pin(_ urls: [URL]) {
        for url in urls where url.isFileURL {
            let path = url.path(percentEncoded: false).droppingSlash
            if !pinned.contains(where: { $0.id == path }), !pins.contains(where: { $0.path == path }) {
                pins.append(FilePin(path: path, bookmark: bookmark(url)))
            }
        }
        savePins()
    }

    public func unpin(_ item: FileItem) {
        guard let index = pinned.firstIndex(where: { $0.id == item.id }) else { return }
        pins.remove(at: index)
        savePins()
        Task { await reload() } // it may be a recent one
    }

    private func savePins() {
        defaults?.set(try? JSONEncoder().encode(pins), forKey: Self.key)
        updatePinned()
        recents.removeAll(where: isPinned)
    }

    /// One item for each pin, in the same order.
    private func updatePinned() {
        pinned = pins.map { pin in
            let path = locate(pin), known = (recents + results + pinned).first { $0.id == path }
            return known ?? FileItem(url: URL(filePath: path), type: Self.type(of: path), lastUsed: nil)
        }
        missing = Set(pinned.map(\.id).filter { !exists($0) })
    }

    private static func type(of path: String) -> String? {
        var isFolder: ObjCBool = false
        // A package, such as a Pages document, is a folder only on the disk.
        guard FileManager.default.fileExists(atPath: path, isDirectory: &isFolder), isFolder.boolValue,
              (path as NSString).pathExtension.isEmpty else { return nil }
        return "public.folder"
    }

    // MARK: Opening

    @discardableResult public func openSelection() -> Bool {
        guard let item = selectedItem else { return false }
        Task { await perform(.open, item) }
        return true
    }

    public func perform(_ action: FileAction, _ item: FileItem) async {
        problem = nil
        do {
            try await act(action, item)
            leave()
        } catch {
            let failure = action == .open ? "couldn’t be opened" : "couldn’t be shown in Finder"
            problem = "“\(item.name)” \(failure). \(error.localizedDescription)"
        }
    }

    public func dismissProblem() { problem = nil }
}
