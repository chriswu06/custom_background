import AppKit
import SwiftUI
import UnderlayCore

/// A few things to do every day.
final class HabitsPanel: PanelContent {
    static let isBuilt = true

    let view: NSView
    private let model: HabitsModel
    private let state = HabitsViewState()
    private var watching: Task<Void, Never>?

    init(context: PanelContext) {
        let file = URL.applicationSupportDirectory.appending(path: "Underlay/habits.json", directoryHint: .notDirectory)
        model = HabitsModel(file: context.isDemo ? nil : file, calendar: {
            // Dates are saved by this calendar, whichever one the Mac shows.
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = .current
            return calendar
        })
        if context.isDemo {
            Self.fill(model)
            state.open = Set(model.habits.prefix(1).map(\.id))
        }
        let hosting = NSHostingView(rootView: HabitsView(model: model, state: state, overlay: context.overlay))
        hosting.sizingOptions = []
        view = hosting
    }

    private static func fill(_ model: HabitsModel) {
        let days = model.days(230)
        for (name, skipped) in [("Read ten pages", [0, 14, 30]), ("Walk to the harbor", [3, 4, 9, 17, 18, 25]), ("Practice the guitar", [1, 2, 6, 8, 12, 15, 20]), ("No phone after ten", [0, 1, 5])] {
            model.add(name)
            let id = model.habits.last!.id
            for (index, day) in days.reversed().enumerated() {
                let isDone = index < 40 ? !skipped.contains(index) : (index * 7 + name.count) % 11 > 3
                if isDone { model.toggle(id, on: day) }
            }
        }
    }

    var takesLetters: Bool { false }
    func focus() { state.addRequests += 1 }

    func handleKey(_ event: NSEvent) -> Bool {
        guard Shortcut.Modifiers(event.modifierFlags).isEmpty, let number = wheelNumber(keyCode: event.keyCode), number <= model.habits.count else { return false }
        if !event.isARepeat { model.toggle(model.habits[number - 1].id) }
        return true
    }

    /// Midnight may pass while the panel is in view.
    func didShow() {
        watching?.cancel()
        watching = Task { [model] in
            while !Task.isCancelled {
                model.checkDay()
                try? await Task.sleep(for: .seconds(20))
            }
        }
    }

    func didHide() {
        watching?.cancel()
        watching = nil
        model.forgetDeleted()
    }

    func shutDown() { didHide() }
}

@MainActor @Observable
final class HabitsViewState {
    /// Goes up when the field for a new habit should get the keyboard.
    var addRequests = 0
    /// Those whose history is shown.
    var open: Set<UUID> = []
}
