import Foundation

extension CalendarEvent {
    /// A new confirmed event built from a write body.
    init(id: String, body: EventBody, calendarID: String) {
        self.init(id: id, status: "confirmed", start: body.start ?? EventDateTime(),
                  end: body.end ?? body.start ?? EventDateTime(), calendarID: calendarID)
        self = applying(body)
    }

    /// This event with a write body's fields merged in, the way a PATCH would change it.
    func applying(_ body: EventBody) -> CalendarEvent {
        var event = self
        if let summary = body.summary { event.summary = summary }
        if let description = body.description { event.description = description.isEmpty ? nil : description }
        if let location = body.location { event.location = location.isEmpty ? nil : location }
        if var start = body.start {
            start.clearsOtherForm = false
            event.start = start
        }
        if var end = body.end {
            end.clearsOtherForm = false
            event.end = end
        }
        if let recurrence = body.recurrence { event.recurrence = recurrence.isEmpty ? nil : recurrence }
        if let attendees = body.attendees { event.attendees = attendees }
        if body.removeConference {
            event.conferenceData = nil
            event.hangoutLink = nil
        } else if let conferenceData = body.conferenceData {
            event.conferenceData = conferenceData
        }
        return event
    }
}
