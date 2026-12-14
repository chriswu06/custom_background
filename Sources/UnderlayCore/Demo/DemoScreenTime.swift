import Foundation

extension ScreenTimeModel {
    /// Made up, and saved nowhere.
    public static func demo(calendar: @escaping () -> Calendar) -> ScreenTimeModel {
        final class Clock { var now = Date() }
        let clock = Clock(), model = ScreenTimeModel(file: nil, calendar: calendar, now: { clock.now })
        model.start()
        let end = clock.now, midnight = calendar().startOfDay(for: end)
        func use(_ id: String, _ name: String, _ minutes: Int) {
            for _ in 0...minutes {
                model.sample(UsedApp(id: id, name: name))
                clock.now += 60
            }
            clock.now -= 60
        }
        clock.now = midnight - 8 * 3600
        use("com.apple.Safari", "Safari", 318)
        model.sample(nil)
        clock.now = midnight + 60
        for (id, name, minutes) in [("com.apple.dt.Xcode", "Xcode", 131), ("com.apple.Safari", "Safari", 74), ("com.apple.iCal", "Calendar", 22),
                                    ("com.apple.Preview", "Preview", 17), ("com.apple.Notes", "Notes", 9), ("com.apple.finder", "Finder", 6)] {
            use(id, name, minutes)
        }
        model.sample(nil)
        // Later today, or the same day if it is still early.
        clock.now = max(end, clock.now)
        return model
    }
}
