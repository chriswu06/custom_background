import Foundation

public enum SimpleRepeat: String, CaseIterable, Sendable {
    case none, daily, weekly, monthly, yearly

    /// nil means the rule is too complex for the editor and must be left unchanged.
    public init?(recurrence: [String]?) {
        guard let recurrence, !recurrence.isEmpty else { self = .none; return }
        guard recurrence.count == 1 else { return nil }
        switch recurrence[0] {
        case "RRULE:FREQ=DAILY": self = .daily
        case "RRULE:FREQ=WEEKLY": self = .weekly
        case "RRULE:FREQ=MONTHLY": self = .monthly
        case "RRULE:FREQ=YEARLY": self = .yearly
        default: return nil
        }
    }

    public var recurrence: [String] {
        switch self {
        case .none: []
        case .daily: ["RRULE:FREQ=DAILY"]
        case .weekly: ["RRULE:FREQ=WEEKLY"]
        case .monthly: ["RRULE:FREQ=MONTHLY"]
        case .yearly: ["RRULE:FREQ=YEARLY"]
        }
    }
}

public enum SendUpdates: String, Sendable { case all, none }

public enum RecurrenceScope: Sendable { case thisEvent, allEvents }
