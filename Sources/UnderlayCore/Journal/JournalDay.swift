import Foundation

/// A date without a time. Always Gregorian, whatever calendar macOS uses, because it names the file.
public struct JournalDay: Hashable, Comparable, Sendable {
    /// "2026-12-12"
    public let name: String

    private static let gregorian: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        return calendar
    }()

    public init(_ date: Date, in timeZone: TimeZone) {
        var calendar = Self.gregorian
        calendar.timeZone = timeZone
        self.init(calendar.dateComponents([.year, .month, .day], from: date))
    }

    /// Nil unless `name` is exactly a date that exists.
    public init?(name: String) {
        let parts = name.split(separator: "-", omittingEmptySubsequences: false)
        guard parts.map(\.utf8.count) == [4, 2, 2],
              name.utf8.allSatisfy({ $0 == UInt8(ascii: "-") || (UInt8(ascii: "0")...UInt8(ascii: "9")).contains($0) }) else { return nil }
        let components = DateComponents(year: Int(parts[0]), month: Int(parts[1]), day: Int(parts[2]))
        guard let date = Self.gregorian.date(from: components) else { return nil }
        self.init(date, in: .gmt)
        guard self.name == name else { return nil } // February 30 became March 2
    }

    private init(_ parts: DateComponents) {
        func digits(_ number: Int?, _ count: Int) -> String {
            let text = String(number ?? 0)
            return String(repeating: "0", count: max(0, count - text.count)) + text
        }
        name = [digits(parts.year, 4), digits(parts.month, 2), digits(parts.day, 2)].joined(separator: "-")
    }

    private var components: DateComponents {
        let numbers = name.split(separator: "-").map { Int($0) }
        return DateComponents(year: numbers[0], month: numbers[1], day: numbers[2], hour: 12)
    }

    /// When the day begins in `calendar`'s time zone.
    public func start(in calendar: Calendar) -> Date {
        var gregorian = Self.gregorian
        gregorian.timeZone = calendar.timeZone
        // From noon, because some nights have no midnight.
        return gregorian.startOfDay(for: gregorian.date(from: components) ?? .distantPast)
    }

    public func adding(days: Int) -> JournalDay {
        let noon = Self.gregorian.date(from: components) ?? .distantPast
        return JournalDay(noon.addingTimeInterval(Double(days) * 86_400), in: .gmt)
    }

    public static func < (a: JournalDay, b: JournalDay) -> Bool { a.name < b.name }
}
