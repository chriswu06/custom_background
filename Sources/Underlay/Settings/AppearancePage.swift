import SwiftUI
import UnderlayCore

struct AppearancePage: View {
    @Bindable var model: SettingsModel

    var body: some View {
        Form {
            Section {
                Picker("Appearance", selection: $model.theme) {
                    Text("Match macOS").tag(Theme.system)
                    Text("Light").tag(Theme.light)
                    Text("Dark").tag(Theme.dark)
                }
                Slider(value: $model.opacity, in: AppSettings.opacityRange) {
                    Text("Translucency")
                } minimumValueLabel: {
                    Text("10%").font(.caption)
                } maximumValueLabel: {
                    Text("100%").font(.caption)
                }
            } footer: {
                SettingsNote("How solid the calendar is in Translucent. Front is always at full strength.")
            }
            Section {
                Picker("Seasonal decorations", selection: $model.decorations) {
                    Text("Follow the date").tag(Decorations.date)
                    Divider()
                    Text("Winter").tag(Decorations.winter)
                    Text("Spring").tag(Decorations.spring)
                    Text("Summer").tag(Decorations.summer)
                    Text("Fall").tag(Decorations.fall)
                    Divider()
                    Text("Off").tag(Decorations.off)
                }
                Toggle("Across the whole screen", isOn: $model.decoratesScreen).disabled(model.decorations == .off)
            } footer: {
                SettingsNote("Shown in Front, behind what you work with. Clicks go through it, and it leaves when you switch to another app. Nothing moves with Reduce Motion or in Low Power Mode.")
            }
            Section {
                Picker("Clock", selection: $model.clock) {
                    Text("Match macOS").tag(ClockStyle.system)
                    Text("12-hour").tag(ClockStyle.twelveHour)
                    Text("24-hour").tag(ClockStyle.twentyFourHour)
                }
                Picker("Week starts on", selection: $model.weekStart) {
                    Text("Match macOS").tag(WeekStart.system)
                    Text("Saturday").tag(WeekStart.saturday)
                    Text("Sunday").tag(WeekStart.sunday)
                    Text("Monday").tag(WeekStart.monday)
                }
            }
        }
    }
}
