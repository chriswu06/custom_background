import Foundation
import Observation

/// The time somewhere, as the Clock tab shows it.
public struct ClockReading: Equatable, Sendable {
    /// "11:42", without AM or PM.
    public let time: String
    /// "PM" on a 12-hour clock, nil on a 24-hour one.
    public let period: String?
    /// "37".
    public let seconds: String

    /// "11" and "42": the time on either side of what separates them, a colon, or a point in some languages. The whole time
    /// as the first, and an empty second, if nothing does.
    public var parts: (hours: String, minutes: String) {
        guard let gap = time.firstIndex(where: { !$0.isNumber }) else { return (time, "") }
        let minutes = time[gap...].drop { !$0.isNumber }
        return (String(time[..<gap]), String(minutes))
    }

    /// `style` carries the user's calendar, locale and 12- or 24-hour choice; its time zone is replaced by `zone`.
    public init(_ date: Date, style: Date.FormatStyle, zone: TimeZone) {
        var style = style
        style.timeZone = zone
        let bare = date.formatted(style.hour(.defaultDigits(amPM: .omitted)).minute())
        let full = date.formatted(style.hour(.defaultDigits(amPM: .abbreviated)).minute())
        time = bare
        let rest = full.replacingOccurrences(of: bare, with: "").trimmingCharacters(in: .whitespaces.union(.init(charactersIn: "\u{202F}")))
        period = rest.isEmpty || full == bare ? nil : rest
        var calendar = style.calendar
        calendar.timeZone = zone
        seconds = String(format: "%02d", calendar.component(.second, from: date))
    }
}

public enum WorldClock {
    /// "New York" for America/New_York, "Buenos Aires" for America/Argentina/Buenos_Aires.
    public static func name(of identifier: String) -> String {
        (identifier.split(separator: "/").last.map(String.init) ?? identifier).replacingOccurrences(of: "_", with: " ")
    }

    /// "+5 h", "−3 h 30 min", or "Same time", for a place compared with here.
    public static func difference(_ zone: TimeZone, from local: TimeZone, at date: Date) -> String {
        let seconds = zone.secondsFromGMT(for: date) - local.secondsFromGMT(for: date)
        guard seconds != 0 else { return "Same time" }
        let minutes = abs(seconds) / 60
        let sign = seconds > 0 ? "+" : "−"
        let hours = minutes / 60, rest = minutes % 60
        return rest == 0 ? "\(sign)\(hours) h" : hours == 0 ? "\(sign)\(rest) min" : "\(sign)\(hours) h \(rest) min"
    }

    /// "Tomorrow" or "Yesterday" when the place is on another date than here, else nil.
    public static func dayWord(_ zone: TimeZone, from local: TimeZone, at date: Date, calendar: Calendar) -> String? {
        func day(_ zone: TimeZone) -> DateComponents {
            var calendar = calendar
            calendar.timeZone = zone
            return calendar.dateComponents([.year, .month, .day], from: date)
        }
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = TimeZone(identifier: "UTC")!
        guard let there = utc.date(from: day(zone)), let here = utc.date(from: day(local)) else { return nil }
        switch utc.dateComponents([.day], from: here, to: there).day ?? 0 {
        case 1...: return "Tomorrow"
        case ..<0: return "Yesterday"
        default: return nil
        }
    }

    /// From 6 in the morning until 6 in the evening there.
    public static func isDaytime(_ zone: TimeZone, at date: Date) -> Bool {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        return (6..<18).contains(calendar.component(.hour, from: date))
    }

    /// Places whose name or region contains `text`, those whose name starts with it first, at most `limit`.
    public static func search(_ text: String, in identifiers: [String] = TimeZone.knownTimeZoneIdentifiers, limit: Int = 8) -> [String] {
        let text = text.trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty else { return [] }
        let places = identifiers.filter { $0.contains("/") && !$0.hasPrefix("Etc/") }
        func matches(_ id: String) -> Bool { id.replacingOccurrences(of: "_", with: " ").localizedStandardContains(text) }
        let starting = places.filter { name(of: $0).lowercased().hasPrefix(text.lowercased()) }
        let others = places.filter { matches($0) && !starting.contains($0) }
        return Array((starting.sorted { name(of: $0) < name(of: $1) } + others).prefix(limit))
    }
}

/// The places the Clock tab shows besides here.
@MainActor @Observable
public final class ClockModel {
    public private(set) var cities: [String]
    private let settings: AppSettings?

    /// Without `defaults`, a few made-up places that are never saved, for the demo.
    public init(defaults: UserDefaults?) {
        settings = defaults.map(AppSettings.init(defaults:))
        cities = settings?.clockCities ?? ["Europe/London", "Asia/Tokyo", "America/Los_Angeles"]
    }

    public func add(_ identifier: String) {
        guard TimeZone(identifier: identifier) != nil, !cities.contains(identifier) else { return }
        cities.append(identifier)
        settings?.clockCities = cities
    }

    public func remove(_ identifier: String) {
        cities.removeAll { $0 == identifier }
        settings?.clockCities = cities
    }
}
