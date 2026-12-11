import Foundation

/// Write payload for Google Calendar insert/patch. Nil fields are omitted.
public struct EventBody: Encodable, Equatable, Sendable {
    public var summary: String?
    public var description: String?
    public var location: String?
    public var start: EventDateTime?
    public var end: EventDateTime?
    public var recurrence: [String]?
    public var attendees: [Attendee]?
    public var conferenceData: ConferenceData?
    /// When true, encodes `"conferenceData": null` to remove the existing Meet link. Never encoded itself.
    public var removeConference: Bool

    public init(summary: String? = nil, description: String? = nil, location: String? = nil,
                start: EventDateTime? = nil, end: EventDateTime? = nil, recurrence: [String]? = nil,
                attendees: [Attendee]? = nil, conferenceData: ConferenceData? = nil,
                removeConference: Bool = false) {
        self.summary = summary
        self.description = description
        self.location = location
        self.start = start
        self.end = end
        self.recurrence = recurrence
        self.attendees = attendees
        self.conferenceData = conferenceData
        self.removeConference = removeConference
    }

    private enum CodingKeys: String, CodingKey {
        case summary, description, location, start, end, recurrence, attendees, conferenceData
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encodeIfPresent(summary, forKey: .summary)
        try c.encodeIfPresent(description, forKey: .description)
        try c.encodeIfPresent(location, forKey: .location)
        try c.encodeIfPresent(start, forKey: .start)
        try c.encodeIfPresent(end, forKey: .end)
        try c.encodeIfPresent(recurrence, forKey: .recurrence)
        try c.encodeIfPresent(attendees, forKey: .attendees)
        if removeConference {
            try c.encodeNil(forKey: .conferenceData)
        } else {
            try c.encodeIfPresent(conferenceData, forKey: .conferenceData)
        }
    }
}

extension EventDateTime {
    public static func timed(_ date: Date, timeZone: TimeZone) -> EventDateTime {
        EventDateTime(dateTime: date, date: nil, timeZone: timeZone.identifier)
    }

    public static func allDay(_ day: Date, calendar: Calendar) -> EventDateTime {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.calendar = Calendar(identifier: .gregorian)
        f.timeZone = calendar.timeZone
        f.dateFormat = "yyyy-MM-dd"
        return EventDateTime(dateTime: nil, date: f.string(from: day), timeZone: nil)
    }
}
