import AppKit
import SwiftUI
import UnderlayCore

/// A viewer for the photo library. It changes nothing in it.
final class PhotosPanel: PanelContent {
    static let isBuilt = true

    let view: NSView
    private let model: PhotosModel
    private let zoomer = PhotoZoomer()

    init(context: PanelContext) {
        let model = PhotosWiring.model(context)
        self.model = model
        let hosting = NSHostingView(rootView: PhotosView(model: model, zoomer: zoomer, overlay: context.overlay))
        hosting.sizingOptions = []
        view = hosting
    }

    func didShow() { model.didShow() }
    func didHide() { model.didHide() }
    func shutDown() { model.shutDown() }

    /// ← and → switch panels while the grid is on screen.
    var usesArrowKeys: Bool { model.viewer.isOpen }

    func handleKey(_ event: NSEvent) -> Bool {
        let modifiers = Shortcut.Modifiers(event.modifierFlags)
        if modifiers.subtracting(.shift) == .command { return handleCommand(event) }
        guard modifiers.isEmpty else { return false }
        return model.viewer.isOpen ? handleViewerKey(event) : handleGridKey(event)
    }

    private func handleCommand(_ event: NSEvent) -> Bool {
        switch event.charactersIgnoringModifiers {
        case "c": return model.copy(nil)
        case "+", "=": return model.viewer.isOpen && zoomer.zoom(larger: true)
        case "-": return model.viewer.isOpen && zoomer.zoom(larger: false)
        case "0": return model.viewer.isOpen && zoomer.fit()
        default: return false
        }
    }

    private func handleViewerKey(_ event: NSEvent) -> Bool {
        switch event.keyCode {
        case 123: model.step(-1)
        case 124: model.step(1)
        case 49: if !event.isARepeat { model.viewer.togglePlay() }
        case 53: model.closeViewer()
        case 125, 126, 36, 76: break // nothing happens, but Return must not look for a text field
        default: return false
        }
        return true
    }

    private func handleGridKey(_ event: NSEvent) -> Bool {
        switch event.keyCode {
        case 126: model.moveSelection(byRows: -1)
        case 125: model.moveSelection(byRows: 1)
        case 36, 76: return model.openSelection()
        default: return false
        }
        return true
    }
}
