import Foundation
import Testing
@testable import UnderlayCore

struct SystemControlsTests {
    @Test func finderOptionsGoWhereFinderReadsThem() {
        let domains = MemoryPreferenceDomains()
        FinderOptions(showsHiddenFiles: true, showsExtensions: true, showsPathBar: false, showsStatusBar: true).write(to: domains)
        #expect(domains.values[.finder]?["AppleShowAllFiles"] as? Bool == true)
        // Extensions are a setting of every app, not only of Finder.
        #expect(domains.values[.global]?["AppleShowAllExtensions"] as? Bool == true)
        #expect(FinderOptions(domains) == FinderOptions(showsHiddenFiles: true, showsExtensions: true, showsPathBar: false, showsStatusBar: true))
    }

    @Test func defaultsWrittenByHandAreRead() {
        // `defaults write com.apple.finder AppleShowAllFiles YES` stores a string.
        let domains = MemoryPreferenceDomains([.finder: ["AppleShowAllFiles": "YES", "ShowPathbar": NSNumber(value: 1)]])
        let options = FinderOptions(domains)
        #expect(options.showsHiddenFiles)
        #expect(options.showsPathBar)
        #expect(!options.showsStatusBar)
    }

    @Test func screenshotsKeepMacOSDefaultsUntilChanged() {
        #expect(ScreenshotOptions(MemoryPreferenceDomains()) == ScreenshotOptions())
        let domains = MemoryPreferenceDomains([.screenshots: ["type": "JPEG", "disable-shadow": true, "location": "/Users/someone/Shots"]])
        let options = ScreenshotOptions(domains)
        #expect(options.format == .jpg)
        #expect(!options.hasShadow)
        #expect(options.folder == "/Users/someone/Shots")
    }

    @Test func keyRepeatSnapsToTheNearestStep() {
        #expect(KeyRepeat.step(of: 2, in: KeyRepeat.rates, default: 5) == 6)
        #expect(KeyRepeat.step(of: 7, in: KeyRepeat.rates, default: 5) == 5)
        #expect(KeyRepeat.step(of: nil, in: KeyRepeat.delays, default: 3) == 3)
        let domains = MemoryPreferenceDomains()
        PointerOptions(repeatRate: 99, repeatDelay: -4, tapToClick: true).write(to: domains)
        #expect(domains.values[.global]?["KeyRepeat"] as? Int == 2)
        #expect(domains.values[.global]?["InitialKeyRepeat"] as? Int == 120)
        // Tap to click is three settings: two trackpads and the one that says what a tap does.
        #expect(domains.values[.trackpad]?["Clicking"] as? Bool == true)
        #expect(domains.values[.bluetoothTrackpad]?["Clicking"] as? Bool == true)
        #expect(domains.values[.globalThisMac]?["com.apple.mouse.tapBehavior"] as? Int == 1)
    }

    @Test func theDockScriptHasOnlyNumbersAndFixedWords() {
        let script = DockOptions(size: 128, magnifies: true, hides: false, edge: .left, effect: .scale).script
        #expect(script.contains("set dock size to 1.000"))
        #expect(script.contains("set screen edge to left"))
        #expect(script.contains("set autohide to false"))
        #expect(DockOptions(size: 4).script.contains("set dock size to 0.000"))
    }

    @Test func hotCornersReadZeroAsNothing() {
        let domains = MemoryPreferenceDomains([.dock: ["wvous-tl-corner": 0, "wvous-br-corner": 13]])
        let corners = HotCorners.read(domains)
        #expect(corners[.topLeft] == HotCornerAction.none)
        #expect(corners[.bottomRight] == .lockScreen)
        HotCorners.write(.quickNote, at: .topRight, to: domains)
        #expect(domains.values[.dock]?["wvous-tr-corner"] as? Int == 14)
        #expect(domains.values[.dock]?["wvous-tr-modifier"] as? Int == 0)
    }

    @Test func theBatterySaysWhatItIsDoing() {
        #expect(BatteryReading(percent: 40, isCharging: true, isOnPower: true, minutesLeft: 65).detail == "Charging, full in 1 h 5 min")
        #expect(BatteryReading(percent: 80, isCharging: false, isOnPower: false, minutesLeft: 120).detail == "2 h left")
        #expect(BatteryReading(percent: 80, isCharging: false, isOnPower: false, minutesLeft: nil).detail == "On battery")
        #expect(BatteryReading(percent: 100, isCharging: false, isOnPower: true, minutesLeft: 0).detail == "Charged")
    }

    @Test func onlyOneModeForEachSizeAndTheSharpOneWins() {
        let current = ScreenMode(width: 1512, height: 982, pixelWidth: 3024, pixelHeight: 1964, refresh: 120)
        let modes = [
            current,
            ScreenMode(width: 1512, height: 982, pixelWidth: 1512, pixelHeight: 982, refresh: 120),
            ScreenMode(width: 1800, height: 1169, pixelWidth: 3600, pixelHeight: 2338, refresh: 60),
            ScreenMode(width: 1800, height: 1169, pixelWidth: 3600, pixelHeight: 2338, refresh: 120),
            ScreenMode(width: 1280, height: 1024, pixelWidth: 1280, pixelHeight: 1024, refresh: 60),
            ScreenMode(width: 1024, height: 665, pixelWidth: 2048, pixelHeight: 1330, refresh: 120, isUsable: false),
        ]
        let choices = ScreenModes.choices(modes, current: current)
        #expect(choices.map(\.title) == ["1512 × 982", "1800 × 1169"])
        #expect(choices.allSatisfy { $0.isSharp })
        #expect(choices.last?.refresh == 120)
    }

    @Test func settingsLinksOpenSystemSettingsOnly() {
        for page in SettingsPage.lockedAway + [.wifi, .bluetooth, .displays, .sound] {
            #expect(page.url.scheme == "x-apple.systempreferences")
        }
    }

    @Test func tabsThatNeedTheInternet() {
        #expect(PanelID.news.needsInternet)
        #expect(!PanelID.controls.needsInternet)
        #expect(!PanelID.notes.needsInternet)
    }
}
