import Foundation

public enum Theme: String, CaseIterable, Sendable {
    case system, light, dark
    /// Light or dark after how bright the wallpaper behind the window is, with the glass in its colors.
    case wallpaper
}

/// What Translucent shows after Front.
public enum BackgroundContent: String, CaseIterable, Sendable {
    case calendar
    /// The tab used last, if it is a calm one.
    case lastTab
}

public enum ClockStyle: String, CaseIterable, Sendable {
    case system, twelveHour, twentyFourHour
}

public enum WeekStart: String, CaseIterable, Sendable {
    case system, saturday, sunday, monday
}

/// `base` with the user's choices for how times look and which day comes first.
public func displayCalendar(base: Calendar, clock: ClockStyle, weekStart: WeekStart) -> Calendar {
    var calendar = base
    if clock != .system {
        var components = Locale.Components(locale: base.locale ?? .current)
        components.hourCycle = clock == .twelveHour ? .oneToTwelve : .zeroToTwentyThree
        calendar.locale = Locale(components: components)
    }
    switch weekStart {
    case .system: break
    case .saturday: calendar.firstWeekday = 7
    case .sunday: calendar.firstWeekday = 1
    case .monday: calendar.firstWeekday = 2
    }
    return calendar
}
