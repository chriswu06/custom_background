import Foundation
import Testing
@testable import UnderlayCore

@MainActor
private final class Lab {
    let board = FakeBoard()
    let defaults = freshSuite()
    let folder = FileManager.default.temporaryDirectory.appending(path: "underlay-clipboard-\(UUID().uuidString)/Clipboard")
    var now = Date(timeIntervalSince1970: 1_800_000_000)
    var app: ClipboardSource? = ClipboardSource(bundleID: "com.example.editor", name: "Editor")

    deinit { try? FileManager.default.removeItem(at: folder.deletingLastPathComponent()) }

    func history(isRecording: Bool = true) async -> ClipboardHistory {
        let history = ClipboardHistory(board: board, disk: ClipboardDisk(folder: folder), defaults: defaults,
                                       source: { [self] in $0.map { ClipboardSource(bundleID: $0, name: "Named") } ?? app }, now: { [self] in now }, pause: .zero)
        await history.load()
        if isRecording { history.start() }
        return history
    }

    /// Copies something in another app, and lets the history look.
    func copy(_ text: String, into history: ClipboardHistory) async {
        now += 1
        board.put(text)
        await history.look()
    }

    var folders: [String] { ((try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []).sorted() }
}

@MainActor @Suite struct ClipboardHistoryTests {
    private let lab = Lab()

    private func texts(_ history: ClipboardHistory) -> [String] { history.items.map(\.text) }

    // MARK: When it records

    @Test func nothingIsReadBeforeStart() async {
        let history = await lab.history(isRecording: false)
        #expect(history.status == .notStarted)
        await lab.copy("a", into: history)
        #expect(history.items.isEmpty && lab.board.reads.isEmpty && lab.folders.isEmpty)
    }

    @Test func startLeavesWhatWasThere() async {
        lab.board.put("before")
        let history = await lab.history()
        #expect(history.status == .recording)
        await history.look()
        #expect(history.items.isEmpty && lab.board.reads.isEmpty)
        await lab.copy("after", into: history)
        #expect(texts(history) == ["after"])
        #expect(history.items[0].source?.name == "Editor" && history.items[0].date == lab.now)
    }

    @Test func whatIsCopiedDuringAPauseIsNeverAdded() async {
        let history = await lab.history()
        await lab.copy("a", into: history)
        history.isPaused = true
        #expect(history.status == .paused)
        await lab.copy("b", into: history)
        history.isPaused = false
        await history.look()
        #expect(texts(history) == ["a"])
        await lab.copy("c", into: history)
        #expect(texts(history) == ["c", "a"])
    }

    @Test func pauseAndStartLast() async {
        var history = await lab.history()
        await lab.copy("a", into: history)
        history.isPaused = true
        history.shutDown()
        history = await lab.history(isRecording: false)
        #expect(history.status == .paused && texts(history) == ["a"])
        history.isPaused = false
        #expect(history.status == .recording)
    }

    @Test func whatWasCopiedWhileUnderlayWasNotRunningIsNotAdded() async {
        var history = await lab.history()
        history.shutDown()
        lab.board.put("meanwhile")
        history = await lab.history(isRecording: false)
        await history.look()
        #expect(history.status == .recording && history.items.isEmpty)
    }

    // MARK: Permission

    @Test func startAsksOnceAndWaits() async {
        lab.board.access = .notAsked
        lab.board.answer = .asks
        let history = await lab.history()
        #expect(lab.board.asked == 1 && history.status == .needsAccess(.asks))
        await lab.copy("a", into: history)
        #expect(lab.board.reads.isEmpty)
        lab.board.access = .allowed
        await history.look()
        // It was copied before the user allowed it.
        #expect(history.status == .recording && history.items.isEmpty)
        await lab.copy("b", into: history)
        #expect(texts(history) == ["b"])
    }

    @Test func withAccessNothingIsAsked() async {
        _ = await lab.history()
        #expect(lab.board.asked == 0)
    }

    @Test func lostAccessStopsReading() async {
        let history = await lab.history()
        lab.board.access = .refused
        await lab.copy("a", into: history)
        #expect(history.status == .needsAccess(.refused) && lab.board.reads.isEmpty)
    }

    // MARK: What is left out

    @Test func markedThingsAreLeftOutAndSaidSo() async {
        let history = await lab.history()
        lab.board.put("secret", extra: ["org.nspasteboard.ConcealedType"])
        await history.look()
        #expect(history.items.isEmpty && history.leftOut == .marked && lab.folders.isEmpty)
        await lab.copy("a", into: history)
        #expect(history.leftOut == nil)
    }

    @Test func aMarkThatComesLateRemovesIt() async {
        let history = await lab.history()
        await lab.copy("secret", into: history)
        #expect(history.items.count == 1)
        lab.board.extraTypes = ["org.nspasteboard.ConcealedType"]
        await history.look()
        #expect(history.items.isEmpty && history.leftOut == .marked)
        history.finishWriting()
        #expect(lab.folders.isEmpty)
    }

    @Test func theMarkOfALaterCopyLeavesTheEarlierOne() async {
        let history = await lab.history()
        await lab.copy("a", into: history)
        lab.board.put("secret", extra: ["org.nspasteboard.ConcealedType"])
        await history.look()
        await history.look()
        #expect(texts(history) == ["a"])
    }

    @Test func theSourceCanBeNamedByTheApp() async {
        let history = await lab.history()
        lab.board.put([[("public.utf8-plain-text", Data("a".utf8)), ("org.nspasteboard.source", Data("com.example.other".utf8))]])
        await history.look()
        #expect(history.items.first?.source == ClipboardSource(bundleID: "com.example.other", name: "Named"))
    }

    // MARK: The list

    @Test func theSameThingMovesUp() async {
        let history = await lab.history()
        for text in ["a", "b", "a"] { await lab.copy(text, into: history) }
        #expect(texts(history) == ["a", "b"] && history.items[0].date == lab.now)
        history.finishWriting()
        #expect(lab.folders.count == 2)
    }

    @Test func longTextsAreShortenedInTheListOnly() async {
        let history = await lab.history(), long = String(repeating: "x", count: 5000)
        await lab.copy(long, into: history)
        #expect(history.items[0].text.count == 1000 && history.items[0].length == 5000)
        await history.copy([history.items[0].id])
        #expect(lab.board.written?.parts[0].formats[0].data == Data(long.utf8))
    }

    @Test func theOldestGoFirst() async {
        lab.defaults.set(50, forKey: "clipboard.limit")
        let history = await lab.history()
        for number in 0..<53 { await lab.copy("\(number)", into: history) }
        #expect(history.items.count == 50 && texts(history).first == "52" && texts(history).last == "3")
        history.finishWriting()
        #expect(lab.folders.count == 50)
    }

    @Test func aSmallerLimitAppliesAtOnce() async {
        let history = await lab.history()
        #expect(history.limit == 200)
        for number in 0..<60 { await lab.copy("\(number)", into: history) }
        history.limit = 50
        #expect(history.items.count == 50)
        #expect(await lab.history(isRecording: false).limit == 50)
    }

    @Test func allTogetherHaveALimitToo() {
        func item(_ size: Int) -> ClipboardItem {
            ClipboardItem(id: UUID(), date: .now, kind: .picture, text: "", length: 0, paths: [], source: nil, size: size, identity: "")
        }
        let items = [item(200), item(200), item(200), item(1)]
        #expect(ClipboardHistory.kept(items, limit: 200, size: 500) == 2)
        #expect(ClipboardHistory.kept(items, limit: 1, size: 500) == 1)
        #expect(ClipboardHistory.kept(items, limit: 9, size: 5000) == 4)
    }

    // MARK: Copying again

    @Test func copyingPutsEverythingBackAndMovesItUp() async {
        let history = await lab.history()
        let rich = [[("public.rtf", Data("rich".utf8) as Data?), ("public.utf8-plain-text", Data("a".utf8))]]
        lab.board.put(rich)
        await history.look()
        await lab.copy("b", into: history)
        lab.now += 1
        #expect(await history.copy([history.items[1].id]))
        #expect(lab.board.written?.parts[0].formats.map(\.type) == ["public.rtf", "public.utf8-plain-text"])
        #expect(texts(history) == ["a", "b"])
        let reads = lab.board.reads.count
        await history.look()
        #expect(lab.board.reads.count == reads && history.items.count == 2)
    }

    @Test func severalTextsBecomeOne() async {
        let history = await lab.history()
        for text in ["a", "b", "c"] { await lab.copy(text, into: history) }
        // In the order of the list.
        await history.copy(Set([history.items[0].id, history.items[2].id]))
        #expect(lab.board.written?.parts.count == 1)
        #expect(lab.board.written?.parts[0].formats == [.init(type: "public.utf8-plain-text", data: Data("c\na".utf8))])
        #expect(history.items.count == 3)
    }

    @Test func withoutItsFileThereIsNothingToCopy() async {
        let history = await lab.history()
        await lab.copy("a", into: history)
        history.finishWriting()
        try? FileManager.default.removeItem(at: lab.folder)
        #expect(await history.copy([history.items[0].id]) == false)
        #expect(history.problem != nil && lab.board.written == nil)
    }

    // MARK: Deleting

    @Test func deletingRemovesTheFilesAndLeavesTheClipboard() async {
        let history = await lab.history()
        for text in ["a", "b", "c"] { await lab.copy(text, into: history) }
        let count = lab.board.changeCount
        history.click(history.items[1].id)
        history.deleteSelection()
        #expect(texts(history) == ["c", "a"])
        // So that Delete can be pressed again.
        #expect(history.selection == [history.items[1].id])
        history.deleteSelection()
        #expect(texts(history) == ["c"] && history.selection == [history.items[0].id])
        history.finishWriting()
        #expect(lab.folders == [history.items[0].id.uuidString])
        history.clearAll()
        history.finishWriting()
        #expect(history.items.isEmpty && history.selection.isEmpty && lab.folders.isEmpty && lab.board.changeCount == count)
        await history.look()
        #expect(history.items.isEmpty)
    }

    // MARK: Selection

    @Test func selecting() async {
        let history = await lab.history()
        for text in ["e", "d", "c", "b", "a"] { await lab.copy(text, into: history) }
        func selected() -> String { history.items.filter { history.selection.contains($0.id) }.map(\.text).joined() }
        func id(_ text: String) -> UUID { history.items.first { $0.text == text }!.id }
        history.click(id("b"))
        history.click(id("d"), extending: true)
        #expect(selected() == "bcd")
        history.click(id("a"), extending: true)
        #expect(selected() == "ab")
        history.click(id("e"), toggling: true)
        #expect(selected() == "abe")
        history.click(id("a"), toggling: true)
        #expect(selected() == "be")
        history.click(id("c"))
        #expect(selected() == "c")
        history.move(1)
        #expect(selected() == "d")
        history.move(1, extending: true)
        #expect(selected() == "de")
        history.move(1)
        #expect(selected() == "e")
        history.selectAll()
        #expect(selected() == "abcde")
        history.clearSelection()
        history.move(1)
        #expect(selected() == "a")
        history.clearSelection()
        history.move(-1)
        #expect(selected() == "e")
    }

    // MARK: Files

    @Test func itComesBackAfterARestart() async {
        var history = await lab.history()
        lab.board.put([[("public.png", pngData(4))]])
        await history.look()
        await lab.copy("a", into: history)
        let items = history.items
        history.shutDown()
        history = await lab.history()
        #expect(history.items == items && history.items.map(\.kind) == [.text, .picture])
    }

    @Test func onlyTheUserCanOpenItAndTimeMachineSkipsIt() async throws {
        let history = await lab.history()
        await lab.copy("a", into: history)
        history.finishWriting()
        func mode(_ path: String) throws -> Int? {
            try FileManager.default.attributesOfItem(atPath: lab.folder.path + path)[.posixPermissions] as? Int
        }
        let item = "/" + lab.folders[0]
        #expect(try mode("") == 0o700 && mode(item) == 0o700 && mode(item + "/item.json") == 0o600 && mode(item + "/content.plist") == 0o600)
        #expect(try lab.folder.resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup == true)
    }

    @Test func brokenOnesAreRemoved() async throws {
        var history = await lab.history()
        await lab.copy("a", into: history)
        await lab.copy("b", into: history)
        history.shutDown()
        try Data("{".utf8).write(to: lab.folder.appending(path: history.items[0].id.uuidString + "/item.json"))
        try FileManager.default.createDirectory(at: lab.folder.appending(path: UUID().uuidString), withIntermediateDirectories: true)
        history = await lab.history()
        #expect(texts(history) == ["a"] && lab.folders.count == 1)
    }

    @Test func whatCannotBeSavedIsSaid() async throws {
        try FileManager.default.createDirectory(at: lab.folder.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data().write(to: lab.folder) // a file where the folder should be
        let history = await lab.history()
        await lab.copy("a", into: history)
        #expect(history.items.isEmpty && history.problem != nil)
        #expect(history.problem?.contains("\"a\"") != true)
    }

    @Test func aPictureIsCompressedAndCounted() async {
        let history = await lab.history()
        lab.board.put([[("public.tiff", pngData(300, type: .tiff))]])
        await history.look()
        #expect(history.items.first?.kind == .picture && history.size == history.items[0].size && history.size < 100_000)
        #expect(await history.disk.thumbnail(history.items[0].id, pixels: 64)?.width == 64)
        await history.copy([history.items[0].id])
        #expect(lab.board.written?.parts[0].formats.map(\.type) == ["public.png", "public.tiff"])
    }

    @Test func clearingWhileAPictureIsCompressedLeavesNothing() async {
        let history = await lab.history()
        lab.board.put([[("public.tiff", pngData(1500, type: .tiff))]])
        async let looking: Void = history.look()
        await Task.yield()
        history.clearAll()
        await looking
        #expect(history.items.isEmpty)
        history.finishWriting()
        #expect(lab.folders.isEmpty)
    }
}
