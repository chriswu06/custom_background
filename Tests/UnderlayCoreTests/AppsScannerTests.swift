import Foundation
import Testing
@testable import UnderlayCore

@Suite final class AppsScannerTests {
    /// Without the link "/var", which would not be in the results.
    let root = URL(filePath: "/private" + FileManager.default.temporaryDirectory.path, directoryHint: .isDirectory)
        .appending(path: "apps-\(UUID().uuidString)", directoryHint: .isDirectory)

    init() throws {
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }

    deinit { try? FileManager.default.removeItem(at: root) }

    func folder(_ path: String) -> URL { root.appending(path: path, directoryHint: .isDirectory) }

    /// Makes `path` an app with this Info.plist.
    @discardableResult
    func add(_ path: String, id: String? = nil, plist: [String: Any] = [:], plistAt place: String = "Contents") throws -> URL {
        let app = folder(path)
        let contents = app.appending(path: place, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: contents, withIntermediateDirectories: true)
        var plist = plist
        plist["CFBundleIdentifier"] = id
        plist["CFBundlePackageType"] = "APPL"
        let data = try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
        try data.write(to: contents.appending(path: "Info.plist"))
        return app
    }

    func link(_ path: String, to target: String) throws {
        try FileManager.default.createSymbolicLink(atPath: folder(path).path, withDestinationPath: target)
    }

    func scan(_ folders: [String] = ["A"], apps: [URL] = []) -> [InstalledApp] {
        AppScanner(folders: folders.map(folder), apps: apps, finderName: { $0.lastPathComponent }).scan()
    }

    @Test func findsAppsInSubfoldersButNotInsideApps() throws {
        try add("A/Editor.app", id: "x.editor")
        try add("A/Editor.app/Contents/Helpers/Helper.app", id: "x.helper")
        try add("A/Utilities/Console.app", id: "x.console")
        try add("A/Suite/Tools/Deep.app", id: "x.deep")
        #expect(scan().map(\.name) == ["Console", "Deep", "Editor"])
    }

    @Test func sortsAsFinderDoes() throws {
        for name in ["zebra", "App 10", "App 9", "éclair", "Dog"] { try add("A/\(name).app", id: name) }
        #expect(scan().map(\.name) == ["App 9", "App 10", "Dog", "éclair", "zebra"])
    }

    @Test func namesAreTheOnesFinderShows() throws {
        try add("A/FindMy.app", id: "x.find")
        try add("A/Shown.app", id: "x.shown")
        let names = ["FindMy.app": "Find My", "Shown.app": "Shown.app"] // with "Show all filename extensions" on
        let found = AppScanner(folders: [folder("A")], finderName: { names[$0.lastPathComponent] ?? "?" }).scan()
        #expect(found.map(\.name) == ["Find My", "Shown"])
    }

    @Test func extraAppsAreIncluded() throws {
        let finder = try add("Core/Finder.app", id: "x.finder")
        try add("A/Editor.app", id: "x.editor")
        #expect(scan(apps: [finder]).map(\.id) == ["x.editor", "x.finder"])
    }

    @Test func theSameAppIsListedOnceFromTheFirstFolder() throws {
        try add("A/Suite/Editor.app", id: "x.editor")
        try add("A/Editor Beta.app", id: "x.editor")
        try add("B/Editor.app", id: "x.editor")
        #expect(scan(["A", "B"]).map(\.url.path) == [folder("A/Editor Beta.app").path]) // the least deep one
        #expect(scan(["B", "A"]).map(\.url.path) == [folder("B/Editor.app").path])
    }

    @Test func appsWithoutAnIdentifierAreToldApartByPath() throws {
        // Steam's shortcuts to games have none.
        try add("A/One.app")
        try add("A/Two.app")
        #expect(scan().map(\.id) == [folder("A/One.app").path, folder("A/Two.app").path])
    }

    @Test func menuBarAppsStayAndAppsWithoutAnyWindowGo() throws {
        try add("A/Menu Bar.app", id: "x.menu", plist: ["LSUIElement": true])
        try add("A/Handler.app", id: "x.handler", plist: ["LSBackgroundOnly": true])
        try add("A/Old Handler.app", id: "x.old", plist: ["LSBackgroundOnly": "1"])
        try add("A/Not.app", id: "x.not", plist: ["LSBackgroundOnly": "0"])
        #expect(scan().map(\.name) == ["Menu Bar", "Not"])
    }

    @Test func iPhoneAppsAreFound() throws {
        // They sit in a wrapper, with a link to the real app.
        try add("A/Phone App.app/Wrapper/Inner.app", id: "x.phone", plistAt: "")
        try link("A/Phone App.app/WrappedBundle", to: "Wrapper/Inner.app")
        #expect(scan().map(\.name) == ["Phone App"])
        #expect(scan().map(\.id) == ["x.phone"])
    }

    @Test func hiddenAndUnfinishedAppsAreLeftOut() throws {
        try add("A/.Hidden.app", id: "x.dot")
        var hidden = try add("A/Hidden.app", id: "x.hidden")
        var values = URLResourceValues()
        values.isHidden = true
        try hidden.setResourceValues(values)
        try FileManager.default.createDirectory(at: folder("A/Copying.app/Contents"), withIntermediateDirectories: true)
        try Data().write(to: folder("A").appending(path: "File.app"))
        #expect(scan().isEmpty)
    }

    @Test func aLinkedAppCountsEvenIfTheLinkIsHidden() throws {
        // This is how macOS puts Safari into Applications.
        try add("Elsewhere/Browser.app", id: "x.browser")
        try FileManager.default.createDirectory(at: folder("A"), withIntermediateDirectories: true)
        try link("A/Browser.app", to: "../Elsewhere/Browser.app")
        #expect(lchflags(root.appending(path: "A/Browser.app", directoryHint: .notDirectory).path, UInt32(UF_HIDDEN)) == 0)
        try link("A/Gone.app", to: "../Elsewhere/Gone.app")
        let found = scan()
        #expect(found.map(\.id) == ["x.browser"])
        #expect(found.map(\.url.path) == [folder("A/Browser.app").path])
    }

    @Test func linkedFoldersAreNotFollowed() throws {
        // One could lead back up, or to a disk full of files.
        try add("A/Sub/Editor.app", id: "x.editor")
        try link("A/Sub/Loop", to: "..")
        try link("A/Loop.app", to: "Loop.app")
        #expect(scan().map(\.name) == ["Editor"])
    }

    @Test func missingAndUnreadableFoldersDoNotStopTheRest() throws {
        try add("A/Locked/Secret.app", id: "x.secret")
        try add("A/Editor.app", id: "x.editor")
        try add("B/Player.app", id: "x.player")
        let locked = folder("A/Locked").path
        try FileManager.default.setAttributes([.posixPermissions: 0], ofItemAtPath: locked)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: locked) }
        #expect(scan(["Missing", "A", "B"]).map(\.name) == ["Editor", "Player"])
    }

    @Test func veryDeepFoldersAreNotSearched() throws {
        try add("A/1/2/3/Found.app", id: "x.found")
        try add("A/1/2/3/4/Lost.app", id: "x.lost")
        #expect(scan().map(\.name) == ["Found"])
    }

    @Test func anUpdatedAppIsNotEqualToTheOldOne() throws {
        let app = try add("A/Editor.app", id: "x.editor")
        let before = scan()
        #expect(scan() == before)
        try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSince1970: 1)],
                                              ofItemAtPath: app.appending(path: "Contents/Info.plist").path)
        #expect(scan() != before)
    }
}
