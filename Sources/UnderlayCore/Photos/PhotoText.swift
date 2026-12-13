import Foundation

/// The words around the photos.
public struct PhotoText: Sendable {
    let locale: Locale
    let calendar: Calendar

    public init(locale: Locale = .autoupdatingCurrent, calendar: Calendar = .autoupdatingCurrent) {
        self.locale = locale
        self.calendar = calendar
    }

    private var style: Date.FormatStyle {
        Date.FormatStyle(locale: locale, calendar: calendar, timeZone: calendar.timeZone)
    }

    /// The title above a day or month of the grid.
    public func title(of section: PhotoSection, byMonth: Bool, now: Date = Date()) -> String {
        guard let date = section.date else { return "No Date" }
        if byMonth { return date.formatted(style.month(.wide).year()) }
        let isThisYear = calendar.isDate(date, equalTo: now, toGranularity: .year)
        let day = style.weekday(.wide).day().month(.wide)
        return date.formatted(isThisYear ? day : day.year())
    }

    /// The line below a large photo.
    public func info(_ item: PhotoItem) -> String {
        item.date?.formatted(style.weekday(.wide).day().month(.wide).year().hour().minute()) ?? "No date"
    }

    /// What VoiceOver reads.
    public func spoken(_ item: PhotoItem) -> String {
        let date = item.date?.formatted(style.day().month(.wide).year().hour().minute()) ?? "no date"
        return ([kind(item), date] + (item.isFavorite ? ["favorite"] : [])).joined(separator: ", ")
    }

    private func kind(_ item: PhotoItem) -> String {
        switch item.kind {
        case .photo: return "Photo"
        case .livePhoto: return "Live Photo"
        case .screenshot: return "Screenshot"
        case .video(let seconds):
            let length = Duration.seconds(max(1, seconds.rounded()))
                .formatted(.units(allowed: [.hours, .minutes, .seconds], width: .wide).locale(locale))
            return "Video, \(length)"
        }
    }

    /// Such as 0:07 or 1:02:03.
    public static func length(_ seconds: Double) -> String {
        let seconds = seconds.isFinite ? max(0, Int(seconds.rounded())) : 0
        let (hours, minutes, rest) = (seconds / 3600, seconds / 60 % 60, seconds % 60)
        return hours > 0 ? String(format: "%d:%02d:%02d", hours, minutes, rest) : String(format: "%d:%02d", minutes, rest)
    }
}
