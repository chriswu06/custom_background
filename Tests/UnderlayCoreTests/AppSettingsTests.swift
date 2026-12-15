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

    @Test func onlySongsStartWithoutNotifications() {
        let s = AppSettings(defaults: freshSuite())
        for kind in [NoticeKind.calendar, .terminal, .claude] {
            #expect(s.noticePreferences(kind) == NoticePreferences(isOn: true, inFeed: true, asAlert: true))
        }
        #expect(s.noticePreferences(.spotify) == NoticePreferences(isOn: false, inFeed: true, asAlert: false))
        #expect(s.eventLead == 10)
        #expect(s.tasksAnnouncedOn == nil)
    }

    @Test func notificationSettingsPersist() {
        let suite = freshSuite()
        let s = AppSettings(defaults: suite)
        s.setNoticePreferences(NoticePreferences(isOn: true, inFeed: false, asAlert: true), for: .spotify)
        s.eventLead = 0
        s.tasksAnnouncedOn = "2026-12-12"
        let again = AppSettings(defaults: suite)
        #expect(again.noticePreferences(.spotify) == NoticePreferences(isOn: true, inFeed: false, asAlert: true))
        #expect(again.noticePreferences(.claude) == NoticeKind.claude.standard)
        #expect(again.eventLead == 0)
        #expect(again.tasksAnnouncedOn == "2026-12-12")
        suite.set(7, forKey: "eventLead")
        #expect(again.eventLead == 10)
    }

    @Test func theBackgroundShowsTheCalendarAtFirst() {
        let suite = freshSuite()
        #expect(AppSettings(defaults: suite).backgroundShows == .calendar)
        AppSettings(defaults: suite).backgroundShows = .lastTab
        #expect(AppSettings(defaults: suite).backgroundShows == .lastTab)
        suite.set("something newer", forKey: "backgroundShows")
        #expect(AppSettings(defaults: suite).backgroundShows == .calendar)
    }

    @Test func theDockIconIsOffUntilTurnedOn() {
        let suite = freshSuite()
        #expect(!AppSettings(defaults: suite).showsInDock)
        AppSettings(defaults: suite).showsInDock = true
        #expect(AppSettings(defaults: suite).showsInDock)
    }

    /// It was on by default before: that choice no longer counts.
    @Test func theOldDockSettingIsLeftBehind() {
        let suite = freshSuite()
        suite.set(true, forKey: "showsInDock")
        #expect(!AppSettings(defaults: suite).showsInDock)
    }
}
