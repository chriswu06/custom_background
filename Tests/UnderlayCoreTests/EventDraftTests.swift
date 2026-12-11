import Foundation
import Testing
@testable import UnderlayCore

private func json(_ b: EventBody) throws -> String {
    String(decoding: try JSONEncoder.google.encode(b), as: UTF8.self)
}

private func event(start: EventDateTime, end: EventDateTime, recurrence: [String]? = nil,
                   attendees: [Attendee]? = nil, hangout: String? = nil,
                   summary: String? = "T", location: String? = nil) -> CalendarEvent {
    CalendarEvent(id: "e", summary: summary, location: location, start: start, end: end,
                  recurrence: recurrence, attendees: attendees, hangoutLink: hangout, calendarID: "primary")
}

private let nycTimed = EventDateTime(dateTime: nycDate(2026,12,11,10,0), timeZone: "America/New_York")
private let nycTimedEnd = EventDateTime(dateTime: nycDate(2026,12,11,11,0), timeZone: "America/New_York")

@Test func newTimedDraftBody() {
    var d = EventDraft.new(start: nycDate(2026,12,11,10,0), calendarID: "primary")
    d.title = "Standup"; d.guests = ["a@x.com"]; d.addMeet = true
    let b = d.body(original: nil, calendar: .nyc, requestID: { "req-1" })
    #expect(b.start == EventDateTime(dateTime: nycDate(2026,12,11,10,0), date: nil, timeZone: "America/New_York"))
    #expect(b.end?.dateTime == nycDate(2026,12,11,11,0))
    #expect(b.attendees?.map(\.email) == ["a@x.com"])
    #expect(b.conferenceData?.createRequest?.requestId == "req-1")
    #expect(b.conferenceData?.createRequest?.conferenceSolutionKey.type == "hangoutsMeet")
    #expect(b.recurrence == [])
}

@Test func allDayDraftUsesExclusiveEndDate() {
    var d = EventDraft.new(start: nycDate(2026,12,11,0,0), calendarID: "primary")
    d.isAllDay = true; d.end = nycDate(2026,12,13,0,0)
    let b = d.body(original: nil, calendar: .nyc, requestID: { "r" })
    #expect(b.start == EventDateTime(dateTime: nil, date: "2026-12-11", timeZone: nil))
    #expect(b.end == EventDateTime(dateTime: nil, date: "2026-12-14", timeZone: nil))
}

@Test func draftFromAllDayEventShowsInclusiveEnd() {
    let e = event(start: .init(date: "2026-12-11"), end: .init(date: "2026-12-12"))
    let d = EventDraft(event: e, calendar: .nyc)
    #expect(d.isAllDay)
    #expect(d.start == nycDate(2026,12,11,0,0))
    #expect(d.end == nycDate(2026,12,11,0,0))
    #expect(d.validationError() == nil)
}

@Test func complexRecurrenceIsLeftUnchanged() {
    let e = event(start: nycTimed, end: nycTimedEnd, recurrence: ["RRULE:FREQ=WEEKLY;BYDAY=MO,WE"])
    let d = EventDraft(event: e, calendar: .nyc)
    #expect(d.repeatRule == nil)
    #expect(d.body(original: e, calendar: .nyc, requestID: { "r" }).recurrence == nil)
}

@Test func existingGuestsKeepTheirStatus() {
    let e = event(start: nycTimed, end: nycTimedEnd, attendees: [
        Attendee(email: "a@x.com", responseStatus: .accepted),
        Attendee(email: "b@x.com", responseStatus: .declined)])
    var d = EventDraft(event: e, calendar: .nyc)
    d.guests = ["a@x.com", "c@x.com"]
    let b = d.body(original: e, calendar: .nyc, requestID: { "r" })
    #expect(b.attendees == [Attendee(email: "a@x.com", responseStatus: .accepted),
                            Attendee(email: "c@x.com")])
}

@Test func selfAttendeeIsPreservedButNotListedAsGuest() {
    let me = Attendee(email: "me@x.com", responseStatus: .accepted, isSelf: true)
    let e = event(start: nycTimed, end: nycTimedEnd, attendees: [me, Attendee(email: "a@x.com")])
    var d = EventDraft(event: e, calendar: .nyc)
    #expect(d.guests == ["a@x.com"])
    d.guests = []
    #expect(d.body(original: e, calendar: .nyc, requestID: { "r" }).attendees == [me])
}

@Test func removingAllGuestsSendsEmptyArray() {
    let e = event(start: nycTimed, end: nycTimedEnd, attendees: [Attendee(email: "a@x.com")])
    var d = EventDraft(event: e, calendar: .nyc)
    d.guests = []
    #expect(d.body(original: e, calendar: .nyc, requestID: { "r" }).attendees == [])
}

@Test func existingMeetIsNotRecreated() {
    let e = event(start: nycTimed, end: nycTimedEnd, hangout: "https://meet.google.com/abc")
    let d = EventDraft(event: e, calendar: .nyc)
    #expect(d.hasExistingMeet && d.addMeet)
    let b = d.body(original: e, calendar: .nyc, requestID: { "r" })
    #expect(b.conferenceData == nil)
    #expect(!b.removeConference)
}

@Test func turningOffExistingMeetSendsNull() throws {
    let e = event(start: nycTimed, end: nycTimedEnd, hangout: "https://meet.google.com/abc")
    var d = EventDraft(event: e, calendar: .nyc)
    d.addMeet = false
    let b = d.body(original: e, calendar: .nyc, requestID: { "r" })
    #expect(b.removeConference)
    #expect(try json(b).contains("\"conferenceData\":null"))
    #expect(!(try json(b).contains("removeConference")))
}

@Test func noMeetNoConferenceKey() throws {
    let d = EventDraft.new(start: nycDate(2026,12,11,10,0), calendarID: "primary")
    #expect(!(try json(d.body(original: nil, calendar: .nyc, requestID: { "r" })).contains("conferenceData")))
}

@Test func clearingLocationSendsEmptyString() {
    let e = event(start: nycTimed, end: nycTimedEnd, location: "Room 4")
    var d = EventDraft(event: e, calendar: .nyc)
    d.location = ""
    #expect(d.body(original: e, calendar: .nyc, requestID: { "r" }).location == "")
    #expect(EventDraft.new(start: Date(), calendarID: "p").body(original: nil, calendar: .nyc, requestID: { "r" }).location == nil)
}

@Test func guestsAreTrimmedLowercasedDeduped() {
    var d = EventDraft.new(start: nycDate(2026,12,11,10,0), calendarID: "primary")
    d.guests = [" A@x.com", "a@x.com"]
    #expect(d.body(original: nil, calendar: .nyc, requestID: { "r" }).attendees?.map(\.email) == ["a@x.com"])
}

@Test func validation() {
    var d = EventDraft.new(start: nycDate(2026,12,11,10,0), calendarID: "primary")
    #expect(d.validationError() == nil)
    d.end = d.start
    #expect(d.validationError() == "End must be after start")
    d.isAllDay = true
    #expect(d.validationError() == nil)
    d.end = d.start.addingTimeInterval(-86400)
    #expect(d.validationError() == "End must be after start")
    d.end = d.start; d.guests = ["bob"]
    #expect(d.validationError() == "Invalid guest email: bob")
}

@Test func encodedBodyOmitsNilFields() throws {
    let b = EventBody(start: nycTimed, end: nycTimedEnd)
    let obj = try JSONSerialization.jsonObject(with: JSONEncoder.google.encode(b)) as! [String: Any]
    #expect(Set(obj.keys) == ["end", "start"])
}

@Test func recurringInstanceKeepsSeriesRule() throws {
    let e = try JSONDecoder.google.decode(CalendarEvent.self, from: Fixtures.recurringInstance)
    let d = EventDraft(event: e, calendar: .nyc)
    #expect(d.isRecurringInstance)
    #expect(d.repeatRule == nil)
    #expect(!(try json(d.body(original: e, calendar: .nyc, requestID: { "r" })).contains("recurrence")))
    #expect(!EventDraft.new(start: Date(), calendarID: "p").isRecurringInstance)
}

@Test func switchingTimedToAllDayNullsDateTime() throws {
    let e = event(start: nycTimed, end: nycTimedEnd)
    var d = EventDraft(event: e, calendar: .nyc)
    d.isAllDay = true
    let j = try json(d.body(original: e, calendar: .nyc, requestID: { "r" }))
    #expect(j.contains("\"date\":\"2026-12-11\""))
    #expect(j.components(separatedBy: "\"dateTime\":null").count == 3)
    #expect(j.components(separatedBy: "\"timeZone\":null").count == 3)
}

@Test func switchingAllDayToTimedNullsDate() throws {
    let e = event(start: .init(date: "2026-12-11"), end: .init(date: "2026-12-12"))
    var d = EventDraft(event: e, calendar: .nyc)
    d.isAllDay = false
    d.end = d.start.addingTimeInterval(3600)
    let j = try json(d.body(original: e, calendar: .nyc, requestID: { "r" }))
    #expect(j.components(separatedBy: "\"date\":null").count == 3)
    #expect(j.contains("\"dateTime\":\""))
}

@Test func unchangedFormHasNoNullDateKeys() throws {
    let e = event(start: nycTimed, end: nycTimedEnd)
    let d = EventDraft(event: e, calendar: .nyc)
    #expect(!(try json(d.body(original: e, calendar: .nyc, requestID: { "r" })).contains("null")))
}

@Test func ownAddressAsGuestIsNotDuplicated() {
    let me = Attendee(email: "me@x.com", isSelf: true)
    let e = event(start: nycTimed, end: nycTimedEnd, attendees: [me])
    var d = EventDraft(event: e, calendar: .nyc)
    d.guests = ["ME@x.com", "a@x.com"]
    #expect(d.body(original: e, calendar: .nyc, requestID: { "r" }).attendees?.map(\.email) == ["me@x.com", "a@x.com"])
}
