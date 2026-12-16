import SwiftUI
import UnderlayCore

struct AppearancePage: View {
    private static let calmTabs = PanelID.allCases.filter(\.isCalm).map(\.title).formatted(.list(type: .and))
    @Bindable var model: SettingsModel

    var body: some View {
        Form {
            Section {
                Picker("Light or dark", selection: $model.theme) {
                    Label("Match macOS", systemImage: "circle.lefthalf.filled").tag(Theme.system)
                    Label("Match wallpaper", systemImage: "photo").tag(Theme.wallpaper)
                    Label("Light", systemImage: "sun.max").tag(Theme.light)
                    Label("Dark", systemImage: "moon").tag(Theme.dark)
                }
                .pickerStyle(.segmented)
            } footer: {
                SettingsNote("Match wallpaper looks at the wallpaper behind the window: light or dark after how bright it is, and the glass in its colors. Also in the menu bar: Underlay’s icon → Light or Dark.")
            }
            Section {
                Picker("Front", selection: $model.frontPlacement) {
                    Label("Whole screen", systemImage: "rectangle").tag(FrontPlacement.whole)
                    Label("Left half", systemImage: "rectangle.lefthalf.filled").tag(FrontPlacement.leftHalf)
                    Label("Right half", systemImage: "rectangle.righthalf.filled").tag(FrontPlacement.rightHalf)
                }
                .pickerStyle(.segmented)
            } footer: {
                SettingsNote("On a half, Front fills that half of its screen, and another app, such as VS Code, can have the other half: drag its window to that edge of the screen, or choose Window → Move & Resize in it. Underlay stays in front on its half while you work in the other app. Translucent keeps its own place. \(model.shortcuts[.half].title) (Settings → Shortcuts) switches between the whole screen and the half chosen here. Also in the menu bar: Underlay’s icon → Front.")
            }
            Section {
                Picker("Background shows", selection: $model.backgroundShows) {
                    Text("Calendar").tag(BackgroundContent.calendar)
                    Text("Last tab").tag(BackgroundContent.lastTab)
                }
                Slider(value: $model.opacity, in: AppSettings.opacityRange) {
                    Text("Translucency")
                } minimumValueLabel: {
                    Text("10%").font(.caption)
                } maximumValueLabel: {
                    Text("100%").font(.caption)
                }
            } footer: {
                SettingsNote("For Translucent, after you leave Front. Last tab keeps \(Self.calmTabs). From any other tab it goes back to the calendar, so mail, chats and files aren’t left on the desktop; the web pages show whatever is open in them. The slider sets how solid the background is; Front is always at full strength.")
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
            } footer: {
                SettingsNote("Shown in Front: on the tabs, along the bottom edge and on the top edge of the window. They never cover anything or take a click. Nothing moves with Reduce Motion or in Low Power Mode.")
            }
            Section {
                Toggle("Clay", isOn: Binding(get: { model.clay == .shown }, set: { model.clay = $0 ? .shown : .off }))
            } footer: {
                SettingsNote("Clay, Underlay’s mole, stands at the bottom corner of the window in the season’s outfit. In Translucent he turns to glass, like everything on the desktop, and in Front he is solid. He takes no clicks. Nothing moves with Reduce Motion or in Low Power Mode.")
            }
            Section {
                Toggle("Play animations from Clay’s folder", isOn: $model.clayFolder).disabled(model.clay == .off)
                LabeledContent("Clay’s folder") {
                    Button("Show in Finder") {
                        try? FileManager.default.createDirectory(at: ClayRive.dropFolder, withIntermediateDirectories: true)
                        NSWorkspace.shared.open(ClayRive.dropFolder)
                    }
                }
            } footer: {
                SettingsNote("For animating Clay. While this is on, a \(ClayRive.fileName) put in Clay’s folder plays at once, in place of the one inside Underlay; take it out to go back. Underlay reads that file with its own permissions, so turn this off if you don’t animate Clay. Links and files over 20 MB are never read.")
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
