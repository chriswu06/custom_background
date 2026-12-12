import Foundation
import Testing
@testable import UnderlayCore

struct EditorLogicTests {
    private let geometry = WeekGeometry(calendar: .nyc)

    // MARK: Clicked slot → start time

    @Test func slotRoundsDownToTheHour() {
        let week = nycDate(2026, 12, 6, 0, 0)
        #expect(geometry.slotStart(weekStart: week, dayIndex: 3, y: 15.9 * 48, hourHeight: 48)
                == nycDate(2026, 12, 9, 15, 0))
    }

    @Test func slotStaysInsideTheDayAndWeek() {
        let week = nycDate(2026, 12, 6, 0, 0)
        #expect(geometry.slotStart(weekStart: week, dayIndex: 9, y: 5000, hourHeight: 48)
                == nycDate(2026, 12, 12, 23, 0))
        #expect(geometry.slotStart(weekStart: week, dayIndex: -1, y: -5, hourHeight: 48) == week)
    }

    @Test func slotIsWallClockTimeOnADSTDay() {
        let week = nycDate(2027, 3, 14, 0, 0) // clocks go forward at 02:00
        #expect(geometry.slotStart(weekStart: week, dayIndex: 0, y: 15 * 48, hourHeight: 48)
                == nycDate(2027, 3, 14, 15, 0))
    }

    // MARK: Changing times

    private func draft(_ start: Date, _ end: Date, allDay: Bool = false) -> EventDraft {
        var d = EventDraft.new(start: start, calendarID: "c")
        d.end = end
        d.isAllDay = allDay
        return d
    }

    @Test func movingTheStartKeepsTheDuration() {
        var d = draft(nycDate(2026, 12, 9, 15, 0), nycDate(2026, 12, 9, 16, 30))
        d.moveStart(to: nycDate(2026, 12, 10, 9, 0), calendar: .nyc)
        #expect(d.end == nycDate(2026, 12, 10, 10, 30))
    }

    @Test func movingAnAllDayStartKeepsTheDayCountAcrossDST() {
        var d = draft(nycDate(2027, 3, 10, 0, 0), nycDate(2027, 3, 12, 0, 0), allDay: true)
        d.moveStart(to: nycDate(2027, 3, 13, 0, 0), calendar: .nyc)
        #expect(d.end == nycDate(2027, 3, 15, 0, 0))
    }

    @Test func turningAllDayOffGivesAnAllDayEventAValidTime() {
        var d = draft(nycDate(2026, 12, 9, 0, 0), nycDate(2026, 12, 9, 0, 0), allDay: true)
        d.setAllDay(false, calendar: .nyc)
        #expect(d.start == nycDate(2026, 12, 9, 9, 0))
        #expect(d.end == nycDate(2026, 12, 9, 10, 0))
        #expect(d.validationError() == nil)
    }

    @Test func togglingAllDayOnAndOffKeepsTheOriginalTimes() {
        var d = draft(nycDate(2026, 12, 9, 15, 0), nycDate(2026, 12, 9, 16, 0))
        d.setAllDay(true, calendar: .nyc)
        #expect(d.isAllDay && d.validationError() == nil)
        d.setAllDay(false, calendar: .nyc)
        #expect(d.start == nycDate(2026, 12, 9, 15, 0) && d.end == nycDate(2026, 12, 9, 16, 0))
    }

    // MARK: HTML descriptions

    private func htmlEvent() -> CalendarEvent {
        CalendarEvent(id: "e", summary: "T", description: "<p>Agenda</p><b>Q1</b>",
                      start: .timed(nycDate(2026, 12, 9, 15, 0), timeZone: Calendar.nyc.timeZone),
                      end: .timed(nycDate(2026, 12, 9, 16, 0), timeZone: Calendar.nyc.timeZone))
    }

    @Test func draftShowsAnHTMLDescriptionAsTextAndLeavesItAloneWhenUnedited() {
        let event = htmlEvent()
        let d = EventDraft(event: event, calendar: .nyc)
        #expect(d.notes == "Agenda\nQ1")
        #expect(d.body(original: event, calendar: .nyc, requestID: { "r" }).description == nil)
    }

    @Test func editedNotesReplaceAnHTMLDescription() {
        let event = htmlEvent()
        var d = EventDraft(event: event, calendar: .nyc)
        d.notes = "New"
        #expect(d.body(original: event, calendar: .nyc, requestID: { "r" }).description == "New")
    }
}
