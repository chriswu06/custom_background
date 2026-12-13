import Foundation
import Testing
@testable import UnderlayCore

struct EventDisplayTests {
    private let us = Locale(identifier: "en_US")

    private func timed(_ start: Date, _ end: Date) -> CalendarEvent {
        CalendarEvent(id: "e", start: .timed(start, timeZone: Calendar.nyc.timeZone),
                      end: .timed(end, timeZone: Calendar.nyc.timeZone))
    }

    private func allDay(_ start: String, _ end: String) -> CalendarEvent {
        CalendarEvent(id: "e", start: EventDateTime(date: start), end: EventDateTime(date: end))
    }

    /// Formatters use narrow and thin spaces; compare with plain ones.
    private func label(_ event: CalendarEvent) -> String {
        var calendar = Calendar.nyc
        calendar.locale = us
        return event.timeLabel(geometry: WeekGeometry(calendar: calendar))
            .replacingOccurrences(of: "\u{202F}", with: " ").replacingOccurrences(of: "\u{2009}", with: " ")
    }

    @Test func sameDayTimeLabelNamesTheDayOnce() {
        let event = timed(nycDate(2026, 12, 11, 10, 0), nycDate(2026, 12, 11, 11, 0))
        #expect(label(event) == "Fri, Dec 11 · 10:00 – 11:00 AM")
    }

    @Test func overnightTimeLabelNamesBothDays() {
        let event = timed(nycDate(2026, 12, 8, 22, 0), nycDate(2026, 12, 9, 1, 0))
        #expect(label(event) == "Tue, Dec 8, 10:00 PM – Wed, Dec 9, 1:00 AM")
    }

    @Test func oneDayAllDayLabelIgnoresTheExclusiveEnd() {
        #expect(label(allDay("2026-12-07", "2026-12-08")) == "Mon, Dec 7 · All day")
    }

    @Test func multiDayAllDayLabelEndsOnTheLastIncludedDay() {
        #expect(label(allDay("2026-12-09", "2026-12-12")) == "Wed, Dec 9 – Fri, Dec 11 · All day")
    }

    @Test func otherGuestsLeavesOutTheUser() {
        var event = timed(nycDate(2026, 12, 11, 10, 0), nycDate(2026, 12, 11, 11, 0))
        #expect(event.otherGuests.isEmpty)
        event.attendees = [Attendee(email: "a@x.com"), Attendee(email: "me@x.com", isSelf: true)]
        #expect(event.otherGuests.map(\.email) == ["a@x.com"])
    }

    @Test func plainDescriptionKeepsPlainTextAsIs() {
        #expect(plainDescription("Bring 2 < 3 slides\nAT&T room") == "Bring 2 < 3 slides\nAT&T room")
    }

    @Test func plainDescriptionTurnsHTMLIntoLines() {
        let html = "<p>Agenda&nbsp;for <b>Q1</b></p><ul><li>Budget</li><li>R&amp;D</li></ul>Done<br>Bye"
        #expect(plainDescription(html) == "Agenda for Q1\n• Budget\n• R&D\nDone\nBye")
    }

    @Test func plainDescriptionKeepsLinkTargets() {
        #expect(plainDescription(#"See <a href="https://x.com/a?b=1&amp;c=2">the doc</a>"#)
                == "See the doc (https://x.com/a?b=1&c=2)")
        #expect(plainDescription(#"<a href="https://x.com">https://x.com</a>"#) == "https://x.com")
    }

    @Test func plainDescriptionDecodesAnEscapedEntityOnce() {
        #expect(plainDescription("<b>&amp;lt;</b>") == "&lt;")
    }
}
