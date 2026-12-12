import Foundation

public struct EventDraft: Equatable, Sendable {
    public var title: String
    public var calendarID: String
    public var isAllDay: Bool
    public var start: Date
    /// For all-day drafts this is the last included day (Google's end date is exclusive).
    public var end: Date
    /// nil means the existing rule is complex and is left unchanged.
    public var repeatRule: SimpleRepeat?
    public var location: String
    public var notes: String
    public var guests: [String]
    public var addMeet: Bool
    public var hasExistingMeet: Bool
    /// An instance of a recurring series; its rule lives on the series and is never rewritten here.
    public var isRecurringInstance: Bool

    public init(title: String, calendarID: String, isAllDay: Bool, start: Date, end: Date,
                repeatRule: SimpleRepeat?, location: String, notes: String, guests: [String],
                addMeet: Bool, hasExistingMeet: Bool, isRecurringInstance: Bool = false) {
        self.title = title
        self.calendarID = calendarID
        self.isAllDay = isAllDay
        self.start = start
        self.end = end
        self.repeatRule = repeatRule
        self.location = location
        self.notes = notes
        self.guests = guests
        self.addMeet = addMeet
        self.hasExistingMeet = hasExistingMeet
        self.isRecurringInstance = isRecurringInstance
    }

    public static func new(start: Date, calendarID: String) -> EventDraft {
        EventDraft(title: "", calendarID: calendarID, isAllDay: false, start: start,
                   end: start.addingTimeInterval(3600), repeatRule: SimpleRepeat.none,
                   location: "", notes: "", guests: [], addMeet: false, hasExistingMeet: false)
    }

    public init(event: CalendarEvent, calendar: Calendar) {
        let allDay = event.isAllDay
        let start = event.start.resolvedDate(in: calendar)
        var end = event.end.resolvedDate(in: calendar)
        if allDay {
            end = calendar.date(byAdding: .day, value: -1, to: end) ?? end
        }
        let hasMeet = event.meetURL != nil
        self.init(title: event.summary ?? "", calendarID: event.calendarID, isAllDay: allDay,
                  start: start, end: end,
                  repeatRule: event.recurringEventId != nil ? nil : SimpleRepeat(recurrence: event.recurrence),
                  location: event.location ?? "", notes: plainDescription(event.description ?? ""),
                  guests: (event.attendees ?? []).filter { $0.isSelf != true }.map(\.email),
                  addMeet: hasMeet, hasExistingMeet: hasMeet,
                  isRecurringInstance: event.recurringEventId != nil)
    }

    /// Moves the start and carries the end along, keeping the length (in whole days when all-day).
    public mutating func moveStart(to newStart: Date, calendar: Calendar) {
        if isAllDay {
            let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: start),
                                               to: calendar.startOfDay(for: end)).day ?? 0
            end = calendar.date(byAdding: .day, value: max(0, days), to: newStart) ?? newStart
        } else {
            end = newStart.addingTimeInterval(max(0, end.timeIntervalSince(start)))
        }
        start = newStart
    }

    /// Turning all-day off on an event that has no times gives it 9:00–10:00.
    public mutating func setAllDay(_ allDay: Bool, calendar: Calendar) {
        isAllDay = allDay
        guard !allDay, end <= start else { return }
        start = calendar.date(bySettingHour: 9, minute: 0, second: 0, of: start) ?? start
        end = start.addingTimeInterval(3600)
    }

    private var normalizedGuests: [String] {
        var seen = Set<String>()
        return guests
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
            .filter { !$0.isEmpty && seen.insert($0).inserted }
    }

    public func body(original: CalendarEvent?, calendar: Calendar,
                     requestID: () -> String) -> EventBody {
        var body = EventBody()
        body.summary = title
        body.location = Self.text(location, replacing: original?.location)
        // `notes` is the description as plain text. If it was not edited, leave the original's HTML alone.
        if original?.description.map(plainDescription) != notes {
            body.description = Self.text(notes, replacing: original?.description)
        }

        if isAllDay {
            body.start = .allDay(start, calendar: calendar)
            let exclusiveEnd = calendar.date(byAdding: .day, value: 1, to: end) ?? end
            body.end = .allDay(exclusiveEnd, calendar: calendar)
        } else {
            body.start = .timed(start, timeZone: calendar.timeZone)
            body.end = .timed(end, timeZone: calendar.timeZone)
        }

        body.recurrence = repeatRule?.recurrence

        if let original, original.isAllDay != isAllDay {
            body.start?.clearsOtherForm = true
            body.end?.clearsOtherForm = true
        }

        // Keep the user's own entry (never listed in `guests`) so a patch doesn't drop them.
        let originalAttendees = original?.attendees ?? []
        let selfEmails = Set(originalAttendees.filter { $0.isSelf == true }.map { $0.email.lowercased() })
        let emails = normalizedGuests.filter { !selfEmails.contains($0) }
        if !emails.isEmpty || !originalAttendees.isEmpty {
            let kept = originalAttendees.filter { $0.isSelf == true }
            let guestList = emails.map { email in
                originalAttendees.first { $0.email.lowercased() == email && $0.isSelf != true }
                    ?? Attendee(email: email)
            }
            body.attendees = kept + guestList
        }

        if addMeet && !hasExistingMeet {
            body.conferenceData = ConferenceData(createRequest: .init(
                requestId: requestID(),
                conferenceSolutionKey: .init(type: "hangoutsMeet")))
        } else if !addMeet && hasExistingMeet {
            body.removeConference = true
        }
        return body
    }

    /// An empty field is omitted, unless it must be sent as "" to clear an existing value.
    private static func text(_ value: String, replacing old: String?) -> String? {
        if !value.isEmpty { return value }
        return (old?.isEmpty == false) ? "" : nil
    }

    public func validationError() -> String? {
        if isAllDay ? end < start : end <= start { return "End must be after start" }
        for g in normalizedGuests where !Self.isValidEmail(g) {
            return "Invalid guest email: \(g)"
        }
        return nil
    }

    private static func isValidEmail(_ s: String) -> Bool {
        let parts = s.split(separator: "@", omittingEmptySubsequences: false)
        return parts.count == 2 && !parts[0].isEmpty && !parts[1].isEmpty && parts[1].contains(".")
    }
}
