import Foundation
import Testing
@testable import UnderlayCore

@MainActor
@Suite struct AppsLibraryTests {
    /// Stands in for macOS: hands out the apps and records what would be opened.
    final class FakeMac {
        var apps: [InstalledApp]
        var scans = 0
        /// Runs while the folders are being read.
        var whileScanning: @MainActor () -> Void = {}
        var performed: [String] = []
        var error: (any Error)?
        var left = 0
        /// Runs while an app is being opened.
        var whileOpening: @MainActor () async -> Void = {}
        init(_ names: [String]) { apps = names.map { .named($0) } }
    }

    struct Refusal: LocalizedError {
        var errorDescription: String? { "It is damaged." }
    }

    func make(_ names: [String]) async -> (AppLibrary, FakeMac) {
        let mac = FakeMac(names)
        let opener = AppOpener(
            progress: { action, app in "\(action) \(app.name)…" },
            perform: { action, app in
                mac.performed.append("\(action) \(app.name)")
                await mac.whileOpening()
                if let error = mac.error { throw error }
            })
        let library = AppLibrary(scan: { mac.scans += 1; let apps = mac.apps; mac.whileScanning(); return apps }, opener: opener, leave: { mac.left += 1 })
        library.rescan()
        await library.scanning?.value
        return (library, mac)
    }

    func name(_ library: AppLibrary) -> String? { library.selectedApp?.name }

    // MARK: Scanning

    @Test func aScanFillsTheList() async {
        let (library, _) = await make(["A", "B"])
        #expect(library.results.map(\.name) == ["A", "B"])
        #expect(library.hasScanned)
        #expect(library.selection == nil)
    }

    @Test func changesDuringAScanLeadToOneMore() async {
        let (library, mac) = await make(["A"])
        mac.scans = 0
        mac.whileScanning = {
            mac.whileScanning = {}
            mac.apps.append(.named("B"))
            for _ in 1...5 { library.rescan() }
        }
        library.rescan()
        await library.scanning?.value
        #expect(mac.scans == 2)
        #expect(library.results.map(\.name) == ["A", "B"])
        #expect(library.scanning == nil)
    }

    @Test func aRescanKeepsTheSearchAndTheSelection() async {
        let (library, mac) = await make(["Maps", "Music"])
        library.query = "m"
        library.moveSelection(byRows: 1)
        #expect(name(library) == "Music")
        mac.apps = ["Mail", "Maps", "Music", "Notes"].map { .named($0) }
        library.rescan()
        await library.scanning?.value
        #expect(library.results.map(\.name) == ["Mail", "Maps", "Music"])
        #expect(name(library) == "Music")
        mac.apps = [.named("Mail")]
        library.rescan()
        await library.scanning?.value
        #expect(name(library) == "Mail")
    }

    // MARK: Selection

    @Test func typingSelectsTheBestResultAndClearingSelectsNothing() async {
        let (library, _) = await make(["Calendar", "Mail", "Maps"])
        library.query = "ma"
        #expect(name(library) == "Mail")
        library.query = "map"
        #expect(name(library) == "Maps")
        library.query = "zzz"
        #expect(library.selection == nil)
        library.query = ""
        #expect(library.selection == nil)
    }

    @Test func arrowsMoveByRow() async {
        let (library, _) = await make(["A", "B", "C", "D", "E", "F", "G", "H"]) // 3 rows: ABC DEF GH
        library.columns = 3
        library.moveSelection(byRows: 1)
        #expect(name(library) == "A") // the first press only selects
        library.moveSelection(byRows: 1)
        #expect(name(library) == "D")
        library.moveSelection(byRows: -1)
        library.moveSelection(byRows: -1)
        #expect(name(library) == "A")
        library.select(.named("F"))
        library.moveSelection(byRows: 1)
        #expect(name(library) == "H") // the last row is shorter
        library.moveSelection(byRows: 1)
        #expect(name(library) == "H")
    }

    @Test func arrowsInAnEmptyListDoNothing() async {
        let (library, _) = await make([])
        library.moveSelection(byRows: 1)
        #expect(library.selection == nil)
    }

    @Test func columnsFitTheWidth() {
        #expect(AppLibrary.columns(width: 300, tile: 100, spacing: 10) == 2)
        #expect(AppLibrary.columns(width: 320, tile: 100, spacing: 10) == 3)
        #expect(AppLibrary.columns(width: 20, tile: 100, spacing: 10) == 1)
    }

    // MARK: Opening

    @Test func openingLeavesFrontAndEndsTheSearch() async {
        let (library, mac) = await make(["Mail", "Maps"])
        library.query = "map"
        mac.whileOpening = { #expect(library.progress == "open Maps…"); #expect(mac.left == 0) }
        await library.perform(.open, library.selectedApp!)
        #expect(mac.performed == ["open Maps"])
        #expect(mac.left == 1)
        #expect(library.progress == nil)
        #expect(library.problem == nil)
        #expect(library.query.isEmpty)
    }

    @Test func showingInFinderLeavesFrontToo() async {
        let (library, mac) = await make(["Mail"])
        await library.perform(.reveal, .named("Mail"))
        #expect(mac.performed == ["reveal Mail"])
        #expect(mac.left == 1)
    }

    @Test func aFailureIsShownAndStaysInFront() async {
        let (library, mac) = await make(["Mail", "Maps"])
        mac.error = Refusal()
        library.query = "map"
        mac.scans = 0
        await library.perform(.open, .named("Maps"))
        #expect(library.problem == "Maps couldn’t be opened. It is damaged.")
        #expect(mac.left == 0)
        #expect(library.query == "map")
        await library.scanning?.value
        #expect(mac.scans == 1) // it may have been deleted
        await library.perform(.reveal, .named("Maps"))
        #expect(library.problem == "Maps couldn’t be shown in Finder. It is damaged.")
        mac.error = nil
        await library.perform(.open, .named("Maps"))
        #expect(library.problem == nil)
    }

    @Test func aProblemGoesAwayWhenTypingOrDismissed() async {
        let (library, mac) = await make(["Mail"])
        mac.error = Refusal()
        await library.perform(.open, .named("Mail"))
        library.query = "m"
        #expect(library.problem == nil)
        await library.perform(.open, .named("Mail"))
        library.dismissProblem()
        #expect(library.problem == nil)
    }

    @Test func anAppBeingOpenedIsNotOpenedTwiceButAnotherCanBe() async {
        let (library, mac) = await make(["Mail", "Maps"])
        mac.whileOpening = {
            mac.whileOpening = {}
            await library.perform(.open, .named("Mail"))
            #expect(mac.performed == ["open Mail"])
            await library.perform(.open, .named("Maps"))
        }
        await library.perform(.open, .named("Mail"))
        #expect(mac.performed == ["open Mail", "open Maps"])
        #expect(library.progress == nil)
    }

    // MARK: Running

    @Test func runningAppsAreFoundByIdentifierOrPath() async {
        let (library, _) = await make(["Mail"])
        let shortcut = InstalledApp(bundleID: nil, name: "Game", url: URL(filePath: "/Applications/Game.app"))
        #expect(!library.isRunning(.named("Mail")))
        library.setRunning(["x.Mail", "/Applications/Game.app"])
        #expect(library.isRunning(.named("Mail")))
        #expect(library.isRunning(shortcut))
        library.setRunning([])
        #expect(!library.isRunning(shortcut))
    }
}
