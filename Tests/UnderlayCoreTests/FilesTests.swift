import Foundation
import Testing
@testable import UnderlayCore

@Suite struct FileRulesTests {
    private func isListed(_ path: String) -> Bool { FileRules.isListed("/Users/me/" + path, home: "/Users/me") }

    @Test(arguments: ["Documents/Plan.pdf", "Studio/app", "Pictures/Trip 2.jpg", "Studio/App.xcodeproj",
                      "Library/Mobile Documents/com~apple~CloudDocs/List.txt"])
    func ordinaryFilesAreListed(_ path: String) { #expect(isListed(path)) }

    @Test(arguments: ["Library/Caches/a.db", "Library", ".zshrc", "Studio/app/.git/config", "Applications/Tool.app", "Studio/App.xcodeproj/project.pbxproj",
                      "Pictures/Photos Library.photoslibrary/a.jpg", "Studio/app/node_modules/x/index.js",
                      "Library/Mobile Documents/com~apple~Pages/x.txt"])
    func othersAreNot(_ path: String) { #expect(!isListed(path)) }

    @Test func onlyTheHomeFolderCounts() {
        #expect(!FileRules.isListed("/Users/me2/a.txt", home: "/Users/me"))
        #expect(!FileRules.isListed("/Users/me", home: "/Users/me"))
    }

    @Test func theFolderIsWrittenShort() {
        func folder(_ path: String) -> String { FileItem(url: URL(filePath: path), lastUsed: nil).folder(home: "/Users/me") }
        #expect(folder("/Users/me/Studio/app/a.swift") == "~/Studio/app")
        #expect(folder("/Users/me/a.txt") == "~")
        #expect(folder("/Users/me/Library/Mobile Documents/com~apple~CloudDocs/Work/a.txt") == "iCloud Drive/Work")
        #expect(folder("/Volumes/Disk/a.txt") == "/Volumes/Disk")
    }

    @Test func aSearchNeedsTwoLetters() {
        #expect(FileRules.words(in: "  budget 2026 ") == ["budget", "2026"])
        #expect(FileRules.words(in: "a").isEmpty)
        #expect(FileRules.words(in: " ").isEmpty)
    }
}

@MainActor @Suite struct FilesModelTests {
    private final class Index: FileIndex {
        var used: [FileItem] = [], found: [FileItem] = []
        var asked: [[String]] = [], isCutShort = false
        func recents(since: Date) async -> [FileItem] { used }
        func find(_ words: [String], usedOnly: Bool) async -> [FileItem] {
            if usedOnly { asked.append(words) }
            return usedOnly ? found.filter { $0.lastUsed != nil } : isCutShort ? [] : found
        }
    }

    private final class Log { var done: [String] = [], left = 0, error: (any Error)? }

    private let index = Index(), log = Log(), suite = freshSuite()
    private let day = Date(timeIntervalSince1970: 1_800_000_000)

    private func item(_ name: String, used: Double? = nil) -> FileItem {
        FileItem(url: URL(filePath: "/Users/me/" + name), lastUsed: used.map { day + $0 })
    }

    private func make() -> FilesModel {
        FilesModel(index: index, defaults: suite, home: "/Users/me", locate: { $0.path }, exists: { !$0.contains("gone") },
                   perform: { [log] action, item in
                       if let error = log.error { throw error }
                       log.done.append("\(action) \(item.name)")
                   }, leave: { [log] in log.left += 1 })
    }

    @Test func recentFilesComeNewestFirstWithoutThePinnedOnes() async {
        index.used = [item("a.txt", used: 1), item("b.txt", used: 3), item("Library/x", used: 9), item("c.txt", used: 2)]
        let model = make()
        model.pin([item("c.txt").url])
        await model.reload()
        #expect(model.recents.map(\.name) == ["b.txt", "a.txt"])
        #expect(model.pinned.map(\.name) == ["c.txt"])
        #expect(model.shown.map(\.name) == ["c.txt", "b.txt", "a.txt"])
    }

    @Test func pinsAreSavedOnceEachInTheirOrder() {
        let model = make()
        model.pin([item("b").url, item("a").url, item("b").url])
        model.pin([item("a").url])
        #expect(make().pinned.map(\.name) == ["b", "a"])
        model.unpin(model.pinned[0])
        #expect(make().pinned.map(\.name) == ["a"])
        #expect(model.isPinned(item("a")) && !model.isPinned(item("b")))
    }

    @Test func aPinnedFileThatIsGoneStaysAndSaysSo() {
        let model = make()
        model.pin([item("gone.txt").url, item("here.txt").url])
        #expect(model.pinned.map(model.isMissing) == [true, false])
    }

    @Test func aSearchShowsTheBestNameFirstThenTheLastUsed() async {
        index.found = [item("old plan.txt", used: 1), item("the plan.txt", used: 5), item("Plan.txt"), item("node_modules/plan.js"), item("airplane.txt", used: 9)]
        let model = make()
        model.query = "plan"
        await model.searching?.value
        #expect(model.shown.map(\.name) == ["Plan.txt", "the plan.txt", "old plan.txt", "airplane.txt"])
        #expect(model.selectedItem?.name == "Plan.txt")
        #expect(index.asked == [["plan"]])
        model.query = ""
        #expect(model.shown.isEmpty && !model.isSearching)
    }

    @Test func whatWasUsedStaysWhenTheSearchForTheRestIsCutShort() async {
        index.found = [item("plan.txt", used: 1), item("plan 2.txt")]
        index.isCutShort = true
        let model = make()
        model.query = "plan"
        await model.searching?.value
        #expect(model.shown.map(\.name) == ["plan.txt"])
    }

    @Test func wordsInAnyOrderStillMatch() async {
        index.found = [item("2026 budget.numbers")]
        let model = make()
        model.query = "budget 2026"
        await model.searching?.value
        #expect(model.shown.count == 1)
    }

    @Test func onlyTheLastTextTypedIsSearched() async {
        let model = make()
        model.query = "pl"
        model.query = "pla"
        await model.searching?.value
        #expect(index.asked == [["pla"]])
    }

    @Test func theSelectionMovesThroughTheList() async {
        index.used = [item("a", used: 2), item("b", used: 1)]
        let model = make()
        await model.reload()
        #expect(model.selectedItem == nil)
        model.moveSelection(byRows: 1)
        #expect(model.selectedItem?.name == "a")
        model.moveSelection(byRows: 1)
        model.moveSelection(byRows: 1)
        #expect(model.selectedItem?.name == "b")
        model.moveSelection(byRows: -5)
        #expect(model.selectedItem?.name == "a")
    }

    @Test func openingLeavesFrontAndAFailureIsTold() async {
        let model = make()
        await model.perform(.open, item("a.txt"))
        #expect(log.done == ["open a.txt"] && log.left == 1 && model.problem == nil)
        log.error = CocoaError(.fileNoSuchFile)
        await model.perform(.open, item("b.txt"))
        #expect(log.left == 1 && model.problem?.hasPrefix("“b.txt” couldn’t be opened.") == true)
    }
}
