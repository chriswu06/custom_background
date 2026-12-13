import Foundation
import Observation

public struct JournalTiming: Sendable {
    /// From the last key to saving.
    var saveDelay: Duration
    /// Saves at least this often while the typing goes on.
    var longestSaveDelay: Duration
    var retryDelay: Duration
    /// Without a key for this long, the user is no longer in the middle of typing.
    var typingPause: Duration

    public init(saveDelay: Duration = .seconds(1), longestSaveDelay: Duration = .seconds(10), retryDelay: Duration = .seconds(5),
                typingPause: Duration = .seconds(600)) {
        self.saveDelay = saveDelay
        self.longestSaveDelay = longestSaveDelay
        self.retryDelay = retryDelay
        self.typingPause = typingPause
    }
}

/// Text that is only in memory so far, because saving it failed.
public struct UnsavedEntry: Equatable, Identifiable, Sendable {
    public let day: JournalDay
    /// The end of a sentence.
    public let reason: String

    public var id: JournalDay { day }
}

/// Something that happened to a file. Never says what is written in it.
public enum JournalNotice: Equatable, Sendable {
    case otherVersion(of: String, file: String)
    case notTrashed(file: String)

    public var message: String {
        switch self {
        case .otherVersion(let entry, let file): "Another app changed “\(entry)” while you were writing. Your text stays, and the other version is beside it in “\(file)”."
        case .notTrashed(let file): "“\(file)” couldn't be moved to the Trash, so that entry is still there."
        }
    }
}

/// The day on screen and its entry. Saves by itself, and follows what other editors do to the files.
/// Text that can't be saved stays here, for any number of days, until it can.
@MainActor @Observable
public final class JournalStore {
    public let folder: JournalFolder
    public private(set) var today: JournalDay
    public private(set) var day: JournalDay
    /// Why the day's file can't be shown; then nothing can be written either.
    public private(set) var blocked: String?
    /// Oldest day first.
    public private(set) var unsaved: [UnsavedEntry] = []
    /// The days with an entry on disk.
    public private(set) var days: Set<JournalDay> = []
    /// Goes up when `text` became something else than what was typed, so the editor has to take it over.
    public private(set) var revision = 0
    public private(set) var notice: JournalNotice?

    /// Not observed, since every key changes it; `revision` is.
    public var text: String { page.text }

    /// One day's entry while it is open.
    private struct Page {
        let day: JournalDay
        var text = ""
        /// What the file held when last looked at; nil without a file.
        var base: Data?
        /// Something was typed that isn't in the file.
        var isChanged = false
        var blocked: String?
        /// Why the last saving failed.
        var failure: String?
    }

    @ObservationIgnored private var page: Page { didSet { publish() } }
    /// Days that were left without being saved.
    @ObservationIgnored private var leftovers: [JournalDay: Page] = [:] { didSet { publish() } }

    @ObservationIgnored private let timing: JournalTiming
    @ObservationIgnored private let now: () -> Date
    @ObservationIgnored private let timeZone: () -> TimeZone
    @ObservationIgnored private let trash: (URL) throws -> Void
    @ObservationIgnored private let write: (String, Data) throws(NotesProblem) -> Void

    @ObservationIgnored private var watcher: AppFolderWatcher?
    @ObservationIgnored private var saving: Task<Void, Never>?
    @ObservationIgnored private var dateCheck: Task<Void, Never>?
    @ObservationIgnored private var isVisible = false
    @ObservationIgnored private var isShutDown = false
    /// The first key since the last saving.
    @ObservationIgnored private var unsavedSince: Date?
    @ObservationIgnored private var lastTyped = Date.distantPast
    /// The date changed, and the page moves on once nobody types.
    @ObservationIgnored private var isBehind = false

    /// `trash` takes away the file of an emptied entry. `write` replaces a file as a whole.
    public init(folder: JournalFolder, timing: JournalTiming = JournalTiming(), now: @escaping () -> Date = Date.init,
                timeZone: @escaping () -> TimeZone = { .current }, trash: @escaping (URL) throws -> Void,
                write: @escaping (String, Data) throws(NotesProblem) -> Void = JournalFolder.write) {
        self.folder = folder
        self.timing = timing
        self.now = now
        self.timeZone = timeZone
        self.trash = trash
        self.write = write
        let today = JournalDay(now(), in: timeZone())
        self.today = today
        day = today
        page = Self.read(today, in: folder)
        blocked = page.blocked
    }

    /// Tells the views what they show of the pages, if it changed.
    private func publish() {
        let unsaved = (leftovers.values + [page])
            .compactMap { page in page.failure.map { UnsavedEntry(day: page.day, reason: $0) } }
            .sorted { $0.day < $1.day }
        if unsaved != self.unsaved { self.unsaved = unsaved }
        if page.day != day { day = page.day }
        if page.blocked != blocked { blocked = page.blocked }
    }

    /// Follows other editors' changes until `shutDown`.
    public func start() {
        guard watcher == nil, !isShutDown else { return }
        let path = NotesFileIO.realPath(folder.path)
        watcher = AppFolderWatcher(folders: [URL(filePath: path, directoryHint: .isDirectory)], latency: 0.2) { [weak self] in
            self?.reload()
        }
        watcher?.start()
        reload()
    }

    /// The panel is on screen.
    public func appear() {
        checkDate()
        isVisible = true
        reload()
    }

    /// The panel is gone from the screen, and perhaps about to end.
    public func disappear() {
        isVisible = false
        finish()
    }

    public func shutDown() {
        finish()
        isShutDown = true
        watcher?.stop()
        watcher = nil
        saving?.cancel()
        dateCheck?.cancel()
    }

    // MARK: Days

    public func show(_ day: JournalDay) {
        isBehind = false
        guard day != page.day, !isShutDown else { return }
        save(&page, isLeaving: true)
        if page.isChanged { leftovers[page.day] = page }
        page = leftovers.removeValue(forKey: day) ?? Self.read(day, in: folder)
        revision += 1
        unsavedSince = nil
        scheduleRetry()
    }

    /// Follows the date, but not while the user is in the middle of typing.
    public func checkDate() {
        guard !isShutDown else { return }
        let date = JournalDay(now(), in: timeZone())
        if date != today {
            // Whoever looks at another day right now wants to see that one.
            if page.day == today || !isVisible { isBehind = true }
            today = date
        }
        guard isBehind else { return }
        let wait = timing.typingPause - .seconds(now().timeIntervalSince(lastTyped))
        dateCheck?.cancel()
        guard wait > .zero else { return show(today) }
        dateCheck = Task { [weak self] in
            try? await Task.sleep(for: wait)
            if !Task.isCancelled { self?.checkDate() }
        }
    }

    // MARK: Reading

    private static func read(_ day: JournalDay, in folder: JournalFolder) -> Page {
        var page = Page(day: day)
        do {
            guard let data = try NotesFileIO.read(folder.file(day)) else { return page }
            page.base = data
            let text = String(decoding: data, as: UTF8.self)
            if Data(text.utf8) == data {
                page.text = text
            } else {
                page.blocked = "“\(JournalFolder.fileName(day))” isn't UTF-8 text. Underlay can't show it and leaves it alone."
            }
        } catch {
            page.blocked = "“\(JournalFolder.fileName(day))” couldn't be read: \(error.reason). Underlay leaves it alone."
        }
        return page
    }

    /// Looks at the files again. Text that isn't saved yet stays.
    public func reload() {
        guard !isShutDown else { return }
        listDays()
        guard !page.isChanged else { return }
        let file = Self.read(page.day, in: folder)
        guard file.base != page.base || file.blocked != page.blocked else { return }
        page = file
        revision += 1
    }

    private func listDays() {
        let found = folder.days()
        if found != days { days = found }
    }

    // MARK: Writing

    /// `revision` is the one the editor has taken over. Text typed into anything older belongs to
    /// another day, or to a version that is gone.
    public func setText(_ text: String, revision: Int? = nil) {
        guard page.blocked == nil, !isShutDown, revision ?? self.revision == self.revision else { return }
        page.text = text
        page.isChanged = true
        lastTyped = now()
        let since = unsavedSince ?? lastTyped
        unsavedSince = since
        let left = timing.longestSaveDelay - .seconds(lastTyped.timeIntervalSince(since))
        save(after: min(timing.saveDelay, max(left, .zero)))
    }

    /// Saves everything there is to save, without leaving the day.
    public func saveNow() {
        guard !isShutDown else { return }
        save(&page, isLeaving: false)
        saveLeftovers()
        unsavedSince = nil
        scheduleRetry()
    }

    /// Saves, and takes an emptied entry away.
    private func finish() {
        guard !isShutDown else { return }
        save(&page, isLeaving: true)
        saveLeftovers()
        unsavedSince = nil
        scheduleRetry()
    }

    private func saveLeftovers() {
        for (day, var left) in leftovers {
            save(&left, isLeaving: true)
            leftovers[day] = left.isChanged ? left : nil
        }
    }

    private func save(after delay: Duration) {
        saving?.cancel()
        saving = Task { [weak self] in
            try? await Task.sleep(for: delay)
            if !Task.isCancelled { self?.saveNow() }
        }
    }

    /// Nothing is waiting to be saved any more, except what just failed.
    private func scheduleRetry() {
        saving?.cancel()
        if !unsaved.isEmpty { save(after: timing.retryDelay) }
    }

    private func save(_ page: inout Page, isLeaving: Bool) {
        guard page.isChanged else { return }
        guard !page.text.allSatisfy(\.isWhitespace) else {
            page.failure = nil
            // Until then the file keeps the text, so that this is what the Trash gets.
            if isLeaving { clear(&page) }
            return
        }
        let data = Data(page.text.utf8)
        do {
            var current = try NotesFileIO.read(folder.file(page.day))
            if let other = current, other != page.base, other != data {
                notice = .otherVersion(of: JournalFolder.fileName(page.day), file: try folder.moveAside(page.day))
                current = nil
                page.base = nil
            }
            if current != data {
                try folder.make()
                try write(NotesFileIO.realPath(folder.file(page.day)), data)
            }
            page.base = data
            page.isChanged = false
            page.failure = nil
            if !days.contains(page.day) { days.insert(page.day) }
        } catch {
            page.failure = error.reason
        }
    }

    /// Moves the file of an emptied entry to the Trash, unless it holds something new by now.
    private func clear(_ page: inout Page) {
        let file = folder.file(page.day)
        if let base = page.base, let current = try? NotesFileIO.read(file), current == base {
            do {
                try trash(URL(filePath: file, directoryHint: .notDirectory))
            } catch {
                notice = .notTrashed(file: JournalFolder.fileName(page.day))
            }
        }
        page = Self.read(page.day, in: folder)
        revision += 1
        listDays()
    }

    public func dismissNotice() { notice = nil }

    // MARK: Finder

    /// The day's file, or the folder if the day has none. Nil if there is no folder and none can be made.
    public func placeInFinder() -> URL? {
        saveNow()
        let file = folder.file(page.day)
        if NotesFileIO.isFile(file) { return URL(filePath: file, directoryHint: .notDirectory) }
        return folder.placeInFinder()
    }
}

private extension NotesProblem {
    /// What went wrong, as the end of a sentence.
    var reason: String {
        switch self {
        case .unreadable(let reason), .notSaved(let reason): reason
        case .notJSON, .invalid, .newerVersion: "its contents are unexpected" // only said about notes
        }
    }
}
