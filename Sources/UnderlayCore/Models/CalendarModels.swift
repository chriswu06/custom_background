import Foundation

public struct EventDateTime: Codable, Equatable, Sendable {
    public var dateTime: Date?
    public var date: String?
    public var timeZone: String?
    /// Write-side only (not decoded, not compared): encode explicit nulls for the other form,
    /// so a PATCH switching timed/all-day doesn't merge into the stale one.
    public var clearsOtherForm: Bool = false

    public init(dateTime: Date? = nil, date: String? = nil, timeZone: String? = nil,
                clearsOtherForm: Bool = false) {
        self.dateTime = dateTime
        self.date = date
        self.timeZone = timeZone
        self.clearsOtherForm = clearsOtherForm
    }

    public static func == (a: EventDateTime, b: EventDateTime) -> Bool {
        a.dateTime == b.dateTime && a.date == b.date && a.timeZone == b.timeZone
    }

    private enum CodingKeys: String, CodingKey { case dateTime, date, timeZone }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        dateTime = try c.decodeIfPresent(Date.self, forKey: .dateTime)
        date = try c.decodeIfPresent(String.self, forKey: .date)
        timeZone = try c.decodeIfPresent(String.self, forKey: .timeZone)
    }

    /// Writes `dateTime` with the UTC offset of its own `timeZone` (system zone if nil/unknown),
    /// so the offset always matches the zone sent alongside it.
    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        if let dateTime {
            let zone = timeZone.flatMap(TimeZone.init(identifier:)) ?? .current
            try c.encode(formatRFC3339(dateTime, in: zone), forKey: .dateTime)
        }
        try c.encodeIfPresent(date, forKey: .date)
        try c.encodeIfPresent(timeZone, forKey: .timeZone)
        if clearsOtherForm {
            if date != nil {
                if dateTime == nil { try c.encodeNil(forKey: .dateTime) }
                if timeZone == nil { try c.encodeNil(forKey: .timeZone) }
            } else if dateTime != nil {
                try c.encodeNil(forKey: .date)
            }
        }
    }

    public var isAllDay: Bool { dateTime == nil && date != nil }

    /// Timed events resolve to `dateTime`; all-day dates to that day's start in `calendar.timeZone`.
    public func resolvedDate(in calendar: Calendar) -> Date {
        if let dateTime { return dateTime }
        guard let date else { return .distantPast }
        let parts = date.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return .distantPast }
        let comps = DateComponents(year: parts[0], month: parts[1], day: parts[2])
        return calendar.date(from: comps).map { calendar.startOfDay(for: $0) } ?? .distantPast
    }
}

public enum ResponseStatus: String, Codable, Sendable {
    case needsAction, declined, tentative, accepted
}

public struct Attendee: Codable, Equatable, Sendable {
    public var email: String
    public var displayName: String?
    public var responseStatus: ResponseStatus?
    public var isSelf: Bool?
    public var organizer: Bool?
    public var resource: Bool?

    public init(email: String, displayName: String? = nil, responseStatus: ResponseStatus? = nil,
                isSelf: Bool? = nil, organizer: Bool? = nil, resource: Bool? = nil) {
        self.email = email
        self.displayName = displayName
        self.responseStatus = responseStatus
        self.isSelf = isSelf
        self.organizer = organizer
        self.resource = resource
    }

    private enum CodingKeys: String, CodingKey {
        case email, displayName, responseStatus, organizer, resource
        case isSelf = "self"
    }
}

public struct ConferenceData: Codable, Equatable, Sendable {
    public struct ConferenceSolutionKey: Codable, Equatable, Sendable {
        public var type: String
        public init(type: String) { self.type = type }
    }
    public struct CreateRequest: Codable, Equatable, Sendable {
        public var requestId: String
        public var conferenceSolutionKey: ConferenceSolutionKey
        public init(requestId: String, conferenceSolutionKey: ConferenceSolutionKey) {
            self.requestId = requestId
            self.conferenceSolutionKey = conferenceSolutionKey
        }
    }
    public struct EntryPoint: Codable, Equatable, Sendable {
        public var entryPointType: String
        public var uri: String
        public init(entryPointType: String, uri: String) {
            self.entryPointType = entryPointType
            self.uri = uri
        }
    }

    public var createRequest: CreateRequest?
    public var entryPoints: [EntryPoint]?

    public init(createRequest: CreateRequest? = nil, entryPoints: [EntryPoint]? = nil) {
        self.createRequest = createRequest
        self.entryPoints = entryPoints
    }
}

public struct Organizer: Codable, Equatable, Sendable {
    public var email: String?
    public var isSelf: Bool?

    public init(email: String? = nil, isSelf: Bool? = nil) {
        self.email = email
        self.isSelf = isSelf
    }

    private enum CodingKeys: String, CodingKey {
        case email
        case isSelf = "self"
    }
}

public struct CalendarEvent: Codable, Equatable, Identifiable, Sendable {
    public var id: String
    public var status: String?
    public var summary: String?
    public var description: String?
    public var location: String?
    public var colorId: String?
    public var start: EventDateTime
    public var end: EventDateTime
    public var recurrence: [String]?
    public var recurringEventId: String?
    public var originalStartTime: EventDateTime?
    public var attendees: [Attendee]?
    public var organizer: Organizer?
    public var guestsCanModify: Bool?
    public var conferenceData: ConferenceData?
    public var hangoutLink: String?
    public var htmlLink: String?
    /// Which calendar the event was fetched from. Local only; never sent to or read from Google.
    public var calendarID: String = ""

    public init(id: String, status: String? = nil, summary: String? = nil, description: String? = nil,
                location: String? = nil, colorId: String? = nil, start: EventDateTime, end: EventDateTime,
                recurrence: [String]? = nil, recurringEventId: String? = nil,
                originalStartTime: EventDateTime? = nil, attendees: [Attendee]? = nil,
                organizer: Organizer? = nil, guestsCanModify: Bool? = nil,
                conferenceData: ConferenceData? = nil, hangoutLink: String? = nil,
                htmlLink: String? = nil, calendarID: String = "") {
        self.id = id
        self.status = status
        self.summary = summary
        self.description = description
        self.location = location
        self.colorId = colorId
        self.start = start
        self.end = end
        self.recurrence = recurrence
        self.recurringEventId = recurringEventId
        self.originalStartTime = originalStartTime
        self.attendees = attendees
        self.organizer = organizer
        self.guestsCanModify = guestsCanModify
        self.conferenceData = conferenceData
        self.hangoutLink = hangoutLink
        self.htmlLink = htmlLink
        self.calendarID = calendarID
    }

    private enum CodingKeys: String, CodingKey {
        case id, status, summary, description, location, colorId, start, end, recurrence
        case recurringEventId, originalStartTime, attendees, organizer, guestsCanModify
        case conferenceData, hangoutLink, htmlLink
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        status = try c.decodeIfPresent(String.self, forKey: .status)
        summary = try c.decodeIfPresent(String.self, forKey: .summary)
        description = try c.decodeIfPresent(String.self, forKey: .description)
        location = try c.decodeIfPresent(String.self, forKey: .location)
        colorId = try c.decodeIfPresent(String.self, forKey: .colorId)
        recurrence = try c.decodeIfPresent([String].self, forKey: .recurrence)
        recurringEventId = try c.decodeIfPresent(String.self, forKey: .recurringEventId)
        originalStartTime = try c.decodeIfPresent(EventDateTime.self, forKey: .originalStartTime)
        attendees = try c.decodeIfPresent([Attendee].self, forKey: .attendees)
        organizer = try c.decodeIfPresent(Organizer.self, forKey: .organizer)
        guestsCanModify = try c.decodeIfPresent(Bool.self, forKey: .guestsCanModify)
        conferenceData = try c.decodeIfPresent(ConferenceData.self, forKey: .conferenceData)
        hangoutLink = try c.decodeIfPresent(String.self, forKey: .hangoutLink)
        htmlLink = try c.decodeIfPresent(String.self, forKey: .htmlLink)
        // Cancelled instances of recurring events can arrive with only originalStartTime.
        let fallback = originalStartTime ?? EventDateTime()
        start = try c.decodeIfPresent(EventDateTime.self, forKey: .start) ?? fallback
        end = try c.decodeIfPresent(EventDateTime.self, forKey: .end) ?? start
    }

    public var isAllDay: Bool { start.isAllDay }
    public var isCancelled: Bool { status == "cancelled" }
    public var selfAttendee: Attendee? { attendees?.first { $0.isSelf == true } }
    public var myResponse: ResponseStatus? { selfAttendee?.responseStatus }
    public var displayTitle: String {
        if let summary, !summary.isEmpty { return summary }
        return "(No title)"
    }
    /// Google omits `self` when it is false, so a present organizer without it is someone else.
    public var isOrganizer: Bool {
        guard let organizer else { return true }
        return organizer.isSelf ?? false
    }

    public var meetURL: URL? {
        let video = conferenceData?.entryPoints?.first { $0.entryPointType == "video" }
        // Anyone can send an invitation.
        return [hangoutLink, video?.uri].compactMap { $0.flatMap(URL.init(string:)) }.first(where: \.isSafeLink)
    }

    public func canEdit(on calendar: CalendarListEntry?) -> Bool {
        guard let calendar, calendar.isWritable else { return false }
        return isOrganizer || guestsCanModify == true
    }
}

public struct CalendarListEntry: Codable, Equatable, Identifiable, Sendable {
    public var id: String
    public var summary: String
    public var summaryOverride: String?
    public var backgroundColor: String?
    public var foregroundColor: String?
    public var accessRole: String
    public var primary: Bool?

    public init(id: String, summary: String, summaryOverride: String? = nil,
                backgroundColor: String? = nil, foregroundColor: String? = nil,
                accessRole: String, primary: Bool? = nil) {
        self.id = id
        self.summary = summary
        self.summaryOverride = summaryOverride
        self.backgroundColor = backgroundColor
        self.foregroundColor = foregroundColor
        self.accessRole = accessRole
        self.primary = primary
    }

    public var isWritable: Bool { accessRole == "owner" || accessRole == "writer" }
    public var displayName: String { summaryOverride ?? summary }
}

public struct ColorDefinition: Codable, Equatable, Sendable {
    public var background: String
    public var foreground: String

    public init(background: String, foreground: String) {
        self.background = background
        self.foreground = foreground
    }
}

public struct ColorsResponse: Decodable, Sendable {
    public var event: [String: ColorDefinition]
}
