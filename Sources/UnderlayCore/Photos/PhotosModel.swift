import CoreGraphics
import Foundation
import Observation

/// What the panel asks other apps to do.
public struct PhotosOutside {
    /// Opens Photos, and returns once it runs.
    let openPhotos: @MainActor () async throws -> Void
    /// Makes Photos show this item. Photos runs already.
    let showInPhotos: @MainActor (PhotoItem.ID) async throws -> Void
    let openPrivacySettings: @MainActor () -> Void
    /// Puts a file on the clipboard, and says so.
    let copy: @MainActor (URL) -> String
    /// Leaves Front, so that another app is in view.
    let leave: () -> Void

    public init(openPhotos: @escaping @MainActor () async throws -> Void, showInPhotos: @escaping @MainActor (PhotoItem.ID) async throws -> Void,
                openPrivacySettings: @escaping @MainActor () -> Void, copy: @escaping @MainActor (URL) -> String, leave: @escaping () -> Void) {
        self.openPhotos = openPhotos
        self.showInPhotos = showInPhotos
        self.openPrivacySettings = openPrivacySettings
        self.copy = copy
        self.leave = leave
    }
}

/// The photos of an album, read once.
public struct PhotoGrid: Sendable {
    public let list: any PhotoList
    public let days: [PhotoSection]
    public let months: [PhotoSection]
    let timeZone: TimeZone
}

/// The photo library as the panel shows it: the albums, the grid and the large photo.
@MainActor @Observable
public final class PhotosModel {
    public private(set) var access: PhotoAccess
    /// True while macOS shows its question.
    public private(set) var isAsking = false
    public private(set) var albums: [PhotoAlbum] = []
    public private(set) var albumID = PhotoAlbum.ID.all
    /// Nil until the album was read.
    public private(set) var grid: PhotoGrid?
    /// The photo the arrow keys chose, or that was open last.
    public private(set) var selection: PhotoItem?
    /// What is being done right now, such as copying.
    public private(set) var activity: String?
    public private(set) var problem: String?

    public var size: Double {
        didSet { defaults.set(size, forKey: "photos.thumbnailSize") }
    }
    public var showsAlbums: Bool {
        didSet { defaults.set(showsAlbums, forKey: "photos.showsAlbums") }
    }

    public let viewer: PhotoViewer
    @ObservationIgnored public let source: any PhotoSource

    /// Where everything in the grid is, and which part of it is on screen. The grid's view sets both.
    @ObservationIgnored public var layout: PhotoGridLayout?
    @ObservationIgnored public var visibleItems = 0..<0

    @ObservationIgnored private let outside: PhotosOutside
    @ObservationIgnored private let files: PhotoFiles
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let calendar: () -> Calendar
    @ObservationIgnored private var listLoading: Task<Void, Never>?
    @ObservationIgnored private var listIsStale = false
    @ObservationIgnored private var albumsLoading: Task<Void, Never>?
    @ObservationIgnored private var albumsAreStale = false
    @ObservationIgnored private var acting: Task<Void, Never>?

    public init(source: any PhotoSource, outside: PhotosOutside, files: PhotoFiles = PhotoFiles(), defaults: UserDefaults,
                calendar: @escaping () -> Calendar = { .current }) {
        self.source = source
        self.outside = outside
        self.files = files
        self.defaults = defaults
        self.calendar = calendar
        access = source.access
        let saved = defaults.object(forKey: "photos.thumbnailSize") as? Double ?? 120
        size = min(max(saved, PhotoGridLayout.sizes.lowerBound), PhotoGridLayout.sizes.upperBound)
        showsAlbums = defaults.object(forKey: "photos.showsAlbums") as? Bool ?? true
        viewer = PhotoViewer(source: source, files: files)
        source.onChange = { [weak self] in self?.reload() }
    }

    // MARK: On and off screen

    public func didShow() {
        access = source.access
        if !access.canRead {
            // It was taken away while the panel was hidden.
            viewer.close()
            (grid, albums, selection) = (nil, [], nil)
        } else if grid == nil || grid?.timeZone != calendar().timeZone {
            reload()
        }
    }

    public func didHide() { viewer.pause() }

    public func shutDown() {
        listLoading?.cancel()
        albumsLoading?.cancel()
        acting?.cancel()
        viewer.close()
        source.onChange = nil
        source.stop()
        files.removeAll()
    }

    // MARK: Access

    public func askForAccess() async {
        guard access == .notAsked, !isAsking else { return }
        isAsking = true
        await source.requestAccess()
        isAsking = false
        didShow()
    }

    public func openPrivacySettings() {
        outside.openPrivacySettings()
        outside.leave()
    }

    // MARK: Albums and the grid

    public var album: PhotoAlbum? { albums.first { $0.id == albumID } }
    public var showsMonths: Bool { size < PhotoGridLayout.monthsBelow }
    public var sections: [PhotoSection] { (showsMonths ? grid?.months : grid?.days) ?? [] }

    public func select(_ id: PhotoAlbum.ID) {
        viewer.close()
        guard id != albumID else { return }
        albumID = id
        (grid, selection) = (nil, nil)
        listLoading?.cancel()
        listLoading = nil
        loadList()
    }

    func reload() {
        guard access.canRead else { return }
        loadList()
        loadAlbums()
    }

    /// A change during a reading leads to one more, so that a busy library can't keep it from ever ending.
    private func loadList() {
        listIsStale = true
        guard listLoading == nil else { return }
        listLoading = Task { [weak self] in
            while let self, listIsStale, !Task.isCancelled {
                listIsStale = false
                await readList()
            }
            if !Task.isCancelled { self?.listLoading = nil }
        }
    }

    private func readList() async {
        let calendar = calendar()
        let list = await source.list(of: albumID)
        guard !Task.isCancelled else { return }
        guard let list else {
            // The album was deleted. Everything else is still there.
            (albumID, grid, selection) = (.all, nil, nil)
            viewer.close()
            listIsStale = true
            return
        }
        guard list.version != grid?.list.version || calendar.timeZone != grid?.timeZone else { return }
        guard let days = await [PhotoSection].days(of: list, calendar: calendar), !Task.isCancelled else { return }
        grid = PhotoGrid(list: list, days: days, months: days.months(calendar: calendar), timeZone: calendar.timeZone)
        if let id = selection?.id { selection = list.index(of: id).map(list.item(at:)) }
        viewer.update(list)
    }

    private func loadAlbums() {
        albumsAreStale = true
        guard albumsLoading == nil else { return }
        albumsLoading = Task { [weak self] in
            while let self, albumsAreStale, !Task.isCancelled {
                albumsAreStale = false
                let found = await source.albums()
                if !Task.isCancelled, found != albums { albums = found }
            }
            self?.albumsLoading = nil
        }
    }

    // MARK: Selection and the large photo

    /// The selected item's place, as long as it is in the list.
    public var selectedIndex: Int? { selection.flatMap { grid?.list.index(of: $0.id) } }

    /// Without a selection, the first press selects a photo that is on screen.
    public func moveSelection(byRows rows: Int) {
        guard let grid, let layout, layout.count > 0, layout.count == grid.list.count else { return }
        let index: Int
        if let selectedIndex {
            index = layout.item(selectedIndex, movedByRows: rows)
        } else {
            let visible = visibleItems.clamped(to: 0..<layout.count)
            index = visible.isEmpty ? layout.count - 1 : rows < 0 ? visible.upperBound - 1 : visible.lowerBound
        }
        selection = grid.list.item(at: index)
    }

    public func open(_ index: Int) {
        guard let grid, index < grid.list.count else { return }
        viewer.open(index, in: grid.list)
        selection = viewer.item
    }

    /// False if nothing is selected.
    public func openSelection() -> Bool {
        guard let selectedIndex else { return false }
        open(selectedIndex)
        return true
    }

    /// The grid takes over again, with the photo that was open last selected.
    public func closeViewer() {
        selection = viewer.item ?? selection
        viewer.close()
    }

    public func step(_ offset: Int) {
        viewer.step(offset)
        selection = viewer.item ?? selection
    }

    // MARK: Other apps

    /// Puts the original on the clipboard. False if there is nothing to copy.
    @discardableResult
    public func copy(_ item: PhotoItem?) -> Bool {
        guard let item = item ?? viewer.item ?? selection else { return false }
        act("Copying…") { [source, files, outside] model in
            let file = try files.place(for: source.fileInfo(of: item).name)
            do {
                try await source.writeFile(of: item, to: file) { [weak model] in model?.activity = Self.downloading($0) }
                try Task.checkCancellation()
            } catch {
                files.remove(file)
                throw error
            }
            model.activity = outside.copy(file)
            try? await Task.sleep(for: .seconds(1.5))
        }
        return true
    }

    public func showInPhotos(_ item: PhotoItem) {
        act("Opening Photos…") { [outside] _ in
            try await outside.openPhotos()
            outside.leave()
            try await outside.showInPhotos(item.id)
        }
    }

    /// Writes the file of a photo that was dragged to another app.
    public func write(_ item: PhotoItem, to file: URL) async throws {
        defer { if acting == nil { activity = nil } }
        do {
            try await source.writeFile(of: item, to: file) { [weak self] value in
                guard let self, acting == nil else { return }
                activity = Self.downloading(value)
            }
        } catch {
            problem = Self.message(error)
            throw error
        }
    }

    /// One thing at a time: the next one replaces it.
    private func act(_ text: String, _ work: @escaping @MainActor (PhotosModel) async throws -> Void) {
        acting?.cancel()
        (activity, problem) = (text, nil)
        acting = Task { [weak self] in
            guard let self else { return }
            do {
                try await work(self)
            } catch {
                if !Task.isCancelled { problem = Self.message(error) }
            }
            if !Task.isCancelled { (activity, acting) = (nil, nil) }
        }
    }

    public func dismissProblem() { problem = nil }

    private static func downloading(_ value: Double) -> String { "Downloading from iCloud… \(Int(value * 100))%" }

    private static func message(_ error: any Error) -> String { (error as? PhotoError)?.message ?? error.localizedDescription }
}
