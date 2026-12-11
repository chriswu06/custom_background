import Foundation
import Testing
@testable import UnderlayCore

@Test func decodesTimedEventWithMeetAndAttendees() throws {
    let e = try JSONDecoder.google.decode(CalendarEvent.self, from: Fixtures.timedMeetEvent)
    #expect(e.start.dateTime == iso("2026-12-11T15:00:00Z"))
    #expect(e.start.timeZone == "America/New_York")
    #expect(!e.isAllDay)
    #expect(e.meetURL == URL(string: "https://meet.google.com/abc-defg-hij"))
    #expect(e.attendees?.count == 2)
    #expect(e.myResponse == .needsAction)
    #expect(e.isOrganizer == false)
}

@Test func meetURLFallsBackToVideoEntryPoint() throws {
    var e = try JSONDecoder.google.decode(CalendarEvent.self, from: Fixtures.timedMeetEvent)
    e.hangoutLink = nil
    #expect(e.meetURL == URL(string: "https://meet.google.com/abc-defg-hij"))
}

@Test func decodesAllDayEvent() throws {
    let e = try JSONDecoder.google.decode(CalendarEvent.self, from: Fixtures.allDayEvent)
    #expect(e.isAllDay)
    #expect(e.start.resolvedDate(in: .nyc) == nycDate(2026, 12, 11, 0, 0))
}

@Test func decodesRecurringInstanceAndCancelled() throws {
    let e = try JSONDecoder.google.decode(CalendarEvent.self, from: Fixtures.recurringInstance)
    #expect(e.recurringEventId == "series123")
    #expect(e.originalStartTime?.dateTime != nil)
    let c = try JSONDecoder.google.decode(CalendarEvent.self, from: Fixtures.cancelledInstance)
    #expect(c.isCancelled)
}

@Test func decodesFractionalSecondsTimestamps() throws {
    let e = try JSONDecoder.google.decode(CalendarEvent.self, from: Fixtures.fractionalSecondsEvent)
    #expect(e.start.dateTime == iso("2026-12-11T15:00:00Z"))
    #expect(e.end.dateTime == iso("2026-12-11T16:00:00Z"))
}

@Test func calendarIDIsNotEncoded() throws {
    var e = try JSONDecoder.google.decode(CalendarEvent.self, from: Fixtures.allDayEvent)
    e.calendarID = "primary"
    let json = String(decoding: try JSONEncoder.google.encode(e), as: UTF8.self)
    #expect(!json.contains("calendarID"))
}

@Test func encodesDateTimeWithOffsetOfItsOwnTimeZone() throws {
    let dt = EventDateTime(dateTime: iso("2026-12-11T15:00:00Z"), timeZone: "America/New_York")
    let json = String(decoding: try JSONEncoder.google.encode(dt), as: UTF8.self)
    #expect(json.contains("2026-12-11T10:00:00-05:00"))
    #expect(json.contains("America/New_York"))
    let tokyo = EventDateTime(dateTime: iso("2026-12-11T15:00:00Z"), timeZone: "Asia/Tokyo")
    let tokyoJSON = String(decoding: try JSONEncoder.google.encode(tokyo), as: UTF8.self)
    #expect(tokyoJSON.contains("2026-12-12T00:00:00+09:00"))
    // round trip
    let back = try JSONDecoder.google.decode(EventDateTime.self, from: JSONEncoder.google.encode(dt))
    #expect(back == dt)
}

@Test func encodesAllDayDateOnly() throws {
    let d = EventDateTime(date: "2026-12-11")
    let json = String(decoding: try JSONEncoder.google.encode(d), as: UTF8.self)
    #expect(json.contains("2026-12-11"))
    #expect(!json.contains("dateTime"))
}

@Test func emptySummaryShowsNoTitle() {
    let start = EventDateTime(date: "2026-12-11")
    #expect(CalendarEvent(id: "a", start: start, end: start).displayTitle == "(No title)")
    #expect(CalendarEvent(id: "a", summary: "", start: start, end: start).displayTitle == "(No title)")
    #expect(CalendarEvent(id: "a", summary: "Hi", start: start, end: start).displayTitle == "Hi")
}

@Test func calendarListEntryHelpers() {
    let w = CalendarListEntry(id: "c", summary: "Work", summaryOverride: "Mine", accessRole: "writer")
    #expect(w.isWritable)
    #expect(w.displayName == "Mine")
    let r = CalendarListEntry(id: "c", summary: "Work", accessRole: "reader")
    #expect(!r.isWritable)
    #expect(r.displayName == "Work")
}

@Test func decodesColorsResponse() throws {
    let data = Data(##"{"event":{"5":{"background":"#fbd75b","foreground":"#1d1d1d"}}}"##.utf8)
    let r = try JSONDecoder.google.decode(ColorsResponse.self, from: data)
    #expect(r.event["5"] == ColorDefinition(background: "#fbd75b", foreground: "#1d1d1d"))
}

@Test func canEditRules() throws {
    let writable = CalendarListEntry(id: "c", summary: "c", accessRole: "owner")
    let reader = CalendarListEntry(id: "c", summary: "c", accessRole: "reader")
    var e = try JSONDecoder.google.decode(CalendarEvent.self, from: Fixtures.allDayEvent)
    #expect(e.canEdit(on: writable))
    #expect(!e.canEdit(on: reader))
    #expect(!e.canEdit(on: nil))
    e.organizer = Organizer(email: "boss@example.com", isSelf: false)
    #expect(!e.canEdit(on: writable))
    e.guestsCanModify = true
    #expect(e.canEdit(on: writable))
}
