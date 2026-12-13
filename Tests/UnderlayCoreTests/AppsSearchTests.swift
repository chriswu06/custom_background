import Foundation
import Testing
@testable import UnderlayCore

@Suite struct AppsSearchTests {
    func search(_ query: String, in names: [String]) -> [String] {
        AppSearch.results(for: query, in: names.map { .named($0) }).map(\.name)
    }

    @Test func nothingTypedShowsEverything() {
        #expect(search("  ", in: ["B", "A"]) == ["B", "A"])
    }

    @Test func caseAndAccentsDoNotMatter() {
        #expect(search("CAFE", in: ["Café", "Tea"]) == ["Café"])
        #expect(search("ö", in: ["Todoist"]) == ["Todoist"])
    }

    @Test func nameStartsComeBeforeWordStartsThenPartsThenInitials() {
        let names = ["Alpha Notes Oracle", "Keynote", "Quick Note", "Notes"]
        #expect(search("no", in: names) == ["Notes", "Alpha Notes Oracle", "Quick Note", "Keynote"])
        #expect(search("ps", in: ["Photo Studio", "Maps", "PS Remote", "The PS App"])
            == ["PS Remote", "The PS App", "Maps", "Photo Studio"])
    }

    @Test func initialsFindAnApp() {
        #expect(search("vsc", in: ["Visual Studio Code", "Xcode"]) == ["Visual Studio Code"])
        #expect(search("sc", in: ["Visual Studio Code"]) == ["Visual Studio Code"])
        #expect(search("gb", in: ["GarageBand"]) == ["GarageBand"])
        #expect(search("im", in: ["iPhone Mirroring"]) == ["iPhone Mirroring"])
    }

    @Test func wordsInsideCompoundNamesCount() {
        #expect(search("time", in: ["Sometimes", "FaceTime"]) == ["FaceTime", "Sometimes"])
        #expect(search("us", in: ["Focus", "zoom.us"]) == ["zoom.us", "Focus"])
    }

    @Test func aQueryCanSpanWords() {
        #expect(search("studio c", in: ["Visual Studio Code", "Studio"]) == ["Visual Studio Code"])
        #expect(search("xyz", in: ["Visual Studio Code"]).isEmpty)
    }

    @Test func otherScriptsWork() {
        #expect(search("日", in: ["日历", "提醒事项"]) == ["日历"])
    }

    @Test func onlyPlainLettersAndDigitsStartASearch() {
        #expect(AppSearch.starts(with: "a", modifiers: []))
        #expect(AppSearch.starts(with: "Ä", modifiers: .shift))
        #expect(AppSearch.starts(with: "1", modifiers: []))
        #expect(!AppSearch.starts(with: "c", modifiers: .command))
        #expect(!AppSearch.starts(with: "c", modifiers: .control))
        #expect(!AppSearch.starts(with: " ", modifiers: []))
        #expect(!AppSearch.starts(with: "\u{F700}", modifiers: []))
        #expect(!AppSearch.starts(with: "", modifiers: []))
    }
}

extension InstalledApp {
    static func named(_ name: String) -> InstalledApp {
        InstalledApp(bundleID: "x.\(name)", name: name, url: URL(filePath: "/Applications/\(name).app"))
    }
}
