import AppKit
import SwiftUI
import UnderlayCore

/// Mold, Clay's game: sculpt a lump of clay on a turntable to match a shape. This first part plays offline, with no account: the
/// Daily, five shapes a day with a minute each, and Endless, without a timer.
final class MoldPanel: PanelContent {
    static let isBuilt = true

    let view: NSView
    private let game: MoldGame
    private let state = MoldViewState()
    private var ticking: Task<Void, Never>?

    init(context: PanelContext) {
        let file = URL.applicationSupportDirectory.appending(path: "Underlay/mold.json", directoryHint: .notDirectory)
        game = MoldGame(file: context.isDemo ? nil : file, calendar: {
            // The Daily turns at the Mac's midnight, and its dates are saved by this calendar.
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = .current
            return calendar
        })
        let hosting = NSHostingView(rootView: MoldView(game: game, state: state, overlay: context.overlay))
        hosting.sizingOptions = []
        view = hosting
    }

    var takesLetters: Bool { false }

    /// Left and right spin the turntable while there is clay on it.
    var usesArrowKeys: Bool { game.round != nil }

    func handleKey(_ event: NSEvent) -> Bool {
        guard Shortcut.Modifiers(event.modifierFlags).isEmpty else { return false }
        switch (game.phase, event.keyCode) {
        case (.playing, 123), (.finished, 123): state.spins -= 1
        case (.playing, 124), (.finished, 124): state.spins += 1
        case (.playing, 36), (.playing, 76): game.finish()
        case (.playing, 17): state.showsTarget.toggle()
        case (.playing, _):
            guard let number = wheelNumber(keyCode: event.keyCode), number <= MoldStroke.Tool.allCases.count else { return false }
            state.tool = MoldStroke.Tool.allCases[number - 1]
        case (.finished, 36), (.finished, 76):
            if !event.isARepeat { state.continueRequests += 1 }
        default: return false
        }
        return true
    }

    /// The timer is kept by the clock, so a shape's minute runs on while the tab is away; on coming back the shape ends if it's up.
    func didShow() {
        ticking?.cancel()
        ticking = Task { [game] in
            while !Task.isCancelled {
                game.checkDay()
                game.tick()
                try? await Task.sleep(for: .milliseconds(200))
            }
        }
    }

    func didHide() {
        ticking?.cancel()
        ticking = nil
    }

    func shutDown() { didHide() }
}

@MainActor @Observable
final class MoldViewState {
    var tool: MoldStroke.Tool = .push
    /// The see-through target over the clay.
    var showsTarget = true
    /// Quarter turns of the turntable asked for with the arrow keys; the view spins by an eighth for each.
    var spins = 0
    /// Goes up when Return should press the FINISH screen's main button.
    var continueRequests = 0
}
