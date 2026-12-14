import AppKit
import SwiftUI
import UnderlayCore

/// Rounds of work with breaks in between.
final class FocusPanel: PanelContent {
    static let isBuilt = true

    let view: NSView
    var takesLetters: Bool { false }
    private let model: FocusModel
    private let state = FocusViewState()

    init(context: PanelContext) {
        model = SharedFocus.model(context)
        let hosting = NSHostingView(rootView: FocusView(model: model, state: state, overlay: context.overlay) { context.openSettings(.focus) })
        hosting.sizingOptions = []
        view = hosting
    }

    func handleKey(_ event: NSEvent) -> Bool {
        guard event.charactersIgnoringModifiers == " ", Shortcut.Modifiers(event.modifierFlags).isEmpty else { return false }
        if !event.isARepeat { model.toggle() }
        return true
    }

    func didShow() { state.isShown = true }
    func didHide() { state.isShown = false }

    static func follow(isOn: Bool, context: PanelContext) {
        if isOn { _ = SharedFocus.model(context) } else { SharedFocus.end() }
    }

    static func settingsView(context: PanelContext) -> AnyView? { AnyView(FocusSettings(model: SharedFocus.model(context))) }
}

@MainActor @Observable
final class FocusViewState {
    /// The clock in the panel only moves while someone can see it.
    var isShown = false
}

/// The one timer. It runs while the panel is turned on, whether or not it is on screen.
@MainActor
enum SharedFocus {
    private static var current: FocusModel?

    static func model(_ context: PanelContext) -> FocusModel {
        if let current { return current }
        let model = FocusModel(defaults: context.isDemo ? nil : .standard, calendar: { .current }, setQuiet: context.setQuiet, notify: context.notify)
        current = model
        // The second round, so that there is something to see.
        if context.isDemo { for _ in 0..<2 { model.skip() } }
        model.run()
        return model
    }

    static func end() {
        current?.shutDown()
        current = nil
    }
}

struct FocusSettings: View {
    @Bindable var model: FocusModel

    var body: some View {
        Section {
            length("Work", \.work, [10, 15, 20, 25, 30, 40, 45, 50, 60, 90])
            length("Break", \.shortBreak, [3, 5, 10, 15, 20])
            length("Long break", \.longBreak, [10, 15, 20, 30, 45, 60])
            Picker("Long break after", selection: $model.plan.cycle) {
                ForEach(choices([2, 3, 4, 5, 6], model.plan.cycle), id: \.self) { Text($0 == 1 ? "1 round" : "\($0) rounds").tag($0) }
            }
            Toggle("Start breaks by themselves", isOn: $model.plan.startsBreaks)
            Toggle("Start the next round by itself", isOn: $model.plan.startsWork)
        } footer: {
            SettingsNote("New lengths count from the next round or break. During a work round the badges on the tabs and the bell are hidden and no Mac alert appears. What came in meanwhile is under the bell.")
        }
    }

    private func length(_ title: String, _ part: WritableKeyPath<FocusPlan, Int>, _ minutes: [Int]) -> some View {
        Picker(title, selection: Binding { model.plan[keyPath: part] } set: { model.plan[keyPath: part] = $0 }) {
            ForEach(choices(minutes, model.plan[keyPath: part]), id: \.self) { Text(FocusModel.minutes($0)).tag($0) }
        }
    }

    /// With the value in use, should it be another one.
    private func choices(_ list: [Int], _ value: Int) -> [Int] { list.contains(value) ? list : (list + [value]).sorted() }
}
