import Foundation
import Observation

/// What was copied on this Mac. It looks at the clipboard only after the user pressed Start, while it isn't paused and
/// the panel is on.
@MainActor @Observable
public final class ClipboardHistory {
    public enum Status: Equatable, Sendable {
        case notStarted, recording, paused
        /// macOS would ask about every copy, or refuses.
        case needsAccess(ClipboardAccess)
    }

    public private(set) var status = Status.notStarted
    /// Newest first.
    public private(set) var items: [ClipboardItem] = []
    public private(set) var isLoaded = false
    public private(set) var selection: Set<UUID> = []
    /// Why the last thing copied isn't here.
    public private(set) var leftOut: ClipboardLeftOut?
    public private(set) var problem: String?
    /// Goes up with each copy from here, for a word about it on screen.
    public private(set) var copies = 0

    public static let limits = [50, 100, 200, 500, 1000]
    static let sizeLimit = 500_000_000

    public var limit: Int {
        didSet {
            defaults.set(limit, forKey: Key.limit)
            trim()
        }
    }

    public var isPaused: Bool {
        didSet {
            defaults.set(isPaused, forKey: Key.isPaused)
            updateStatus()
        }
    }

    public let disk: ClipboardDisk

    private enum Key {
        static let hasStarted = "clipboard.hasStarted", isPaused = "clipboard.isPaused", limit = "clipboard.limit"
    }

    @ObservationIgnored private let board: any ClipboardBoard
    @ObservationIgnored private let defaults: UserDefaults
    /// The app with this identifier, or else the one in front.
    @ObservationIgnored private let source: (String?) -> ClipboardSource?
    @ObservationIgnored private let now: () -> Date
    /// Between noticing something and reading it, since an app may need a moment to put everything there.
    @ObservationIgnored private let pause: Duration
    @ObservationIgnored private var loop: Task<Void, Never>?

    /// The clipboard's count when it was last looked at.
    @ObservationIgnored private var seen = 0
    /// The last one taken, and the count it had. A mark may still be added to it.
    @ObservationIgnored private var fresh: (id: UUID, count: Int)?
    /// Goes up with Clear All and Pause, so that nothing which is still being worked on is added afterwards.
    @ObservationIgnored private var turn = 0
    @ObservationIgnored private var anchor: UUID?
    /// The end of the selection that the arrow keys move.
    @ObservationIgnored private var lead: UUID?

    public init(board: any ClipboardBoard, disk: ClipboardDisk, defaults: UserDefaults, source: @escaping (String?) -> ClipboardSource?,
                now: @escaping () -> Date = { .now }, pause: Duration = .milliseconds(100)) {
        self.board = board
        self.disk = disk
        self.defaults = defaults
        self.source = source
        self.now = now
        self.pause = pause
        isPaused = defaults.bool(forKey: Key.isPaused)
        let saved = defaults.integer(forKey: Key.limit)
        limit = Self.limits.contains(saved) ? saved : 200
        updateStatus()
    }

    // MARK: Recording

    /// Looks twice a second, since macOS doesn't tell when something is copied.
    public func run() {
        guard loop == nil else { return }
        loop = Task { [weak self] in
            await self?.load()
            while !Task.isCancelled {
                await self?.look()
                try? await Task.sleep(for: .milliseconds(500), tolerance: .milliseconds(100))
            }
        }
    }

    public func shutDown() {
        loop?.cancel()
        turn += 1
        disk.finish()
    }

    func load() async {
        guard !isLoaded else { return }
        let saved = await disk.load()
        items += saved.filter { old in !items.contains { $0.identity == old.identity } }
        isLoaded = true
        trim()
    }

    /// The user wants a history. macOS may ask now.
    public func start() {
        defaults.set(true, forKey: Key.hasStarted)
        isPaused = false
        if status == .needsAccess(.notAsked) { askAgain() }
    }

    /// There may have been nothing on the clipboard to ask about.
    public func askAgain() {
        board.ask()
        updateStatus()
    }

    private func updateStatus() {
        let new: Status = if !defaults.bool(forKey: Key.hasStarted) {
            .notStarted
        } else if isPaused {
            .paused
        } else {
            board.access == .allowed ? .recording : .needsAccess(board.access)
        }
        guard new != status else { return }
        // Whatever is there now was copied before.
        seen = board.changeCount
        (status, fresh, leftOut) = (new, nil, nil)
        turn += 1
    }

    func look() async {
        if case .needsAccess = status { return updateStatus() }
        guard status == .recording else { return }
        let count = board.changeCount
        guard count != seen else { return lookAgain(count) }
        // It may have been taken away.
        updateStatus()
        guard status == .recording else { return }
        let turn = turn
        try? await Task.sleep(for: pause)
        guard turn == self.turn, board.changeCount == count else { return }
        switch ClipboardCapture.take(from: board) {
        case .changed: return
        case .nothing: (seen, leftOut) = (count, nil)
        case .leftOut(let reason): (seen, leftOut) = (count, reason)
        case .taken(let capture):
            (seen, leftOut) = (count, nil)
            await add(capture, count: count)
        }
    }

    /// Some apps add the mark after the text.
    private func lookAgain(_ count: Int) {
        guard let fresh else { return }
        self.fresh = nil
        guard fresh.count == count, ClipboardCapture.isMarked(board) else { return }
        remove([fresh.id])
        leftOut = .marked
    }

    private func add(_ capture: ClipboardCapture, count: Int) async {
        let turn = turn, date = now()
        let named = capture.content.parts.lazy.compactMap { $0.data("org.nspasteboard.source") }.first.flatMap { String(data: $0, encoding: .utf8) }
        let source = source(named)
        guard let capture = await capture.compacted() else {
            if turn == self.turn { leftOut = .tooLarge }
            return
        }
        guard turn == self.turn else { return }
        let item = ClipboardItem(id: UUID(), date: date, kind: capture.kind, text: String(capture.text.prefix(ClipboardItem.textLimit)),
                                 length: capture.text.count, paths: capture.paths, source: source, size: capture.content.size, identity: capture.identity)
        guard await disk.save(item, capture.content) else {
            if turn == self.turn { problem = "What you copied couldn’t be saved. Is the disk full?" }
            return
        }
        guard turn == self.turn else { return disk.remove([item.id]) }
        let same = items.filter { $0.identity == item.identity }.map(\.id)
        let wasSelected = !selection.isDisjoint(with: same)
        remove(same)
        items.insert(item, at: 0)
        if wasSelected { selection.insert(item.id) }
        fresh = (item.id, count)
        trim()
    }

    /// How many of the newest stay.
    static func kept(_ items: [ClipboardItem], limit: Int, size: Int) -> Int {
        var sum = 0
        let fitting = items.prefix(limit).prefix { sum += $0.size; return sum <= size }
        return fitting.count
    }

    private func trim() {
        guard isLoaded else { return }
        remove(items.dropFirst(Self.kept(items, limit: limit, size: Self.sizeLimit)).map(\.id))
    }

    public var size: Int { items.reduce(0) { $0 + $1.size } }

    // MARK: Copying again

    /// Puts these on the clipboard. False if there is nothing to copy.
    @discardableResult
    public func copy(_ ids: Set<UUID>) async -> Bool {
        let chosen = items.filter { ids.contains($0.id) }
        guard !chosen.isEmpty else { return false }
        var contents: [ClipboardContent] = []
        for item in chosen {
            guard let content = await disk.content(of: item.id) else {
                problem = "This couldn’t be read any more."
                return false
            }
            contents.append(content)
        }
        let all = await Self.together(contents, areTexts: chosen.allSatisfy { $0.kind == .text || $0.kind == .link })
        board.write(all)
        // This is no news.
        (seen, fresh, leftOut, problem) = (board.changeCount, nil, nil, nil)
        copies += 1
        if chosen.count == 1, let index = items.firstIndex(where: { $0.id == chosen[0].id }) {
            var item = items.remove(at: index)
            item.date = now()
            items.insert(item, at: 0)
            disk.update(item)
        }
        return true
    }

    public func copySelection() {
        let ids = selection
        Task { await copy(ids) }
    }

    /// Most apps only paste the first of several texts, so those become one.
    @concurrent private static func together(_ contents: [ClipboardContent], areTexts: Bool) async -> ClipboardContent {
        if contents.count > 1, areTexts {
            let text = contents.map { ClipboardCapture($0).text }.joined(separator: "\n")
            return ClipboardContent(parts: [.init(formats: [.init(type: "public.utf8-plain-text", data: Data(text.utf8))])])
        }
        return ClipboardContent(parts: contents.flatMap(\.parts)).restored()
    }

    // MARK: Deleting

    private func remove(_ ids: [UUID]) {
        guard !ids.isEmpty else { return }
        items.removeAll { ids.contains($0.id) }
        selection.subtract(ids)
        disk.remove(ids)
    }

    /// Selects what follows, so that the key can be pressed again.
    public func deleteSelection() {
        guard let last = items.lastIndex(where: { selection.contains($0.id) }) else { return }
        let next = items[(last + 1)...].first ?? items[..<last].last { !selection.contains($0.id) }
        remove(Array(selection))
        if let next { click(next.id) }
    }

    public func clearAll() {
        turn += 1
        (items, selection, fresh, leftOut) = ([], [], nil, nil)
        // Something copied a moment ago goes too, even if it wasn't noticed yet.
        if status == .recording { seen = board.changeCount }
        disk.removeAll()
    }

    public func dismissProblem() { problem = nil }

    /// Until everything is written.
    func finishWriting() { disk.finish() }

    // MARK: Selection

    public func click(_ id: UUID, extending: Bool = false, toggling: Bool = false) {
        if extending, let anchor, let from = index(anchor), let to = index(id) {
            selection = Set(items[min(from, to)...max(from, to)].map(\.id))
            lead = id
            return
        }
        if toggling {
            if selection.remove(id) == nil { selection.insert(id) }
        } else {
            selection = [id]
        }
        (anchor, lead) = (id, id)
    }

    /// Up or down by one. Without a selection it begins at that end.
    public func move(_ offset: Int, extending: Bool = false) {
        guard !items.isEmpty else { return }
        let target = if !selection.isEmpty, let lead, let place = index(lead) {
            min(max(place + offset, 0), items.count - 1)
        } else {
            offset > 0 ? 0 : items.count - 1
        }
        click(items[target].id, extending: extending && !selection.isEmpty)
    }

    /// What should be in view.
    public var focused: UUID? { selection.isEmpty ? nil : lead }

    public func selectAll() { selection = Set(items.map(\.id)) }

    public func clearSelection() { (selection, anchor, lead) = ([], nil, nil) }

    private func index(_ id: UUID) -> Int? { items.firstIndex { $0.id == id } }
}
