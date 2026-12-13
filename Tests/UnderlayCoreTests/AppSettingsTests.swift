import CoreGraphics
import Testing
@testable import UnderlayCore

struct AppSettingsTests {
    @Test func defaults() {
        let s = AppSettings(defaults: freshSuite())
        #expect(s.opacity == 0.85)
        #expect(s.visibility == .translucent)
        #expect(s.panelFrame == nil)
        #expect(s.hiddenCalendarIDs.isEmpty)
    }

    @Test func persistsAcrossInstances() {
        let suite = freshSuite()
        let a = AppSettings(defaults: suite)
        a.opacity = 0.6
        a.visibility = .front
        a.panelFrame = CGRect(x: 10, y: 20, width: 640, height: 480)
        a.hiddenCalendarIDs = ["a@x.com", "b@x.com"]

        let b = AppSettings(defaults: suite)
        #expect(b.opacity == 0.6)
        #expect(b.visibility == .front)
        #expect(b.panelFrame == CGRect(x: 10, y: 20, width: 640, height: 480))
        #expect(b.hiddenCalendarIDs == ["a@x.com", "b@x.com"])
        a.hiddenTaskListIDs = ["L2"]
        #expect(b.hiddenTaskListIDs == ["L2"])

        a.panelFrame = nil
        #expect(AppSettings(defaults: suite).panelFrame == nil)
    }

    @Test func modesSavedBeforeTheRenameStillLoad() {
        let suite = freshSuite()
        for (raw, mode) in [("hidden", OverlayVisibility.invisible), ("desktop", .translucent), ("front", .front)] {
            suite.set(raw, forKey: "visibility")
            #expect(AppSettings(defaults: suite).visibility == mode)
        }
    }

    @Test func opacityClampsAtBothEnds() {
        let s = AppSettings(defaults: freshSuite())
        s.opacity = 0.05
        #expect(s.opacity == 0.1)
        s.opacity = 5
        #expect(s.opacity == 1.0)
    }
}
