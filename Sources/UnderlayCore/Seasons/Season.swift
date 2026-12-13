import Foundation

public enum Season: String, Sendable, CaseIterable {
    case winter, spring, summer, fall

    /// By whole months: winter is December to February in the north.
    public static func on(_ date: Date, calendar: Calendar, isSouthern: Bool) -> Season {
        // Other calendars' months don't follow the seasons.
        var gregorian = Calendar(identifier: .gregorian)
        gregorian.timeZone = calendar.timeZone
        let quarter = gregorian.component(.month, from: date) % 12 / 3
        return allCases[(quarter + (isSouthern ? 2 : 0)) % 4]
    }

    /// Whether most of a region, such as "AU", lies south of the equator.
    public static func isSouthern(region: String?) -> Bool { region.map(southernRegions.contains) ?? false }

    private static let southernRegions: Set<String> = [
        "AO", "AQ", "AR", "AS", "AU", "BI", "BO", "BR", "BW", "CC", "CD", "CK", "CL", "CX", "EC", "FJ", "FK", "GS", "HM", "ID", "IO",
        "KM", "LS", "MG", "MU", "MW", "MZ", "NA", "NC", "NF", "NR", "NU", "NZ", "PE", "PF", "PG", "PN", "PY", "RE", "RW", "SB", "SC",
        "SH", "SZ", "TF", "TK", "TL", "TO", "TV", "TZ", "UY", "VU", "WF", "WS", "YT", "ZA", "ZM", "ZW",
    ]

    /// When fireflies come out and pumpkins glow.
    public static func isEvening(_ date: Date, calendar: Calendar) -> Bool {
        !(6..<18).contains(calendar.component(.hour, from: date))
    }
}

/// The user's choice for the scenes on top of the panel tabs.
public enum Decorations: String, Sendable, CaseIterable {
    /// Follow the date.
    case date
    case winter, spring, summer, fall
    case off

    /// Nil: no decorations.
    public func season(on date: Date, calendar: Calendar, isSouthern: Bool) -> Season? {
        self == .date ? .on(date, calendar: calendar, isSouthern: isSouthern) : Season(rawValue: rawValue)
    }
}
