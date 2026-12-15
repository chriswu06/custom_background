import AppKit
import SwiftUI
import UnderlayCore

/// The time here, large, and in the places the user added.
final class ClockPanel: PanelContent {
    static let isBuilt = true

    let view: NSView
    var takesLetters: Bool { false }
    private let state = ClockViewState()

    init(context: PanelContext) {
        let model = ClockModel(defaults: context.isDemo ? nil : .standard)
        let hosting = NSHostingView(rootView: ClockView(model: model, state: state, overlay: context.overlay))
        hosting.sizingOptions = []
        view = hosting
    }

    /// Return opens the field for another city.
    func focus() { state.isAdding = true }

    func didShow() { state.isShown = true }
    func didHide() { state.isShown = false; state.isAdding = false }
}

@MainActor @Observable
final class ClockViewState {
    /// The seconds only move while someone can see them.
    var isShown = false
    var isAdding = false
}
