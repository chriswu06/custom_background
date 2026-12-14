import AppKit
import UnderlayCore

/// The small window for jotting down a note or a task, from any app.
@MainActor
final class QuickCapture {
    private let model: CaptureModel
    private let window = SwitcherWindow(title: "Quick Capture")

    init(model: CaptureModel) {
        self.model = model
        window.panel.onKey = { [weak self] in self?.handleKey($0) ?? false }
    }

    func toggle() {
        if window.isOpen { window.close() } else { open() }
    }

    func open() {
        model.open()
        guard window.show(QuickCaptureView(model: model, save: { [weak self] in self?.save() }), size: QuickCaptureView.size,
                          band: QuickCaptureView.barHeight, radius: FrontBackdrop.radius), !model.text.isEmpty else { return }
        // A field that gets the keyboard selects its text, and the next key would replace what was kept.
        Task { [weak self] in
            for _ in 0..<20 {
                if let field = self?.window.panel.firstResponder as? NSTextView {
                    return field.setSelectedRange(NSRange(location: field.string.utf16.count, length: 0))
                }
                try? await Task.sleep(for: .milliseconds(10))
            }
        }
    }

    private func save() {
        Task {
            // The window may have been closed by hand meanwhile, and opened again for the next one.
            if await model.save(), model.text.isEmpty { window.close() }
        }
    }

    private enum Key {
        static let `return`: UInt16 = 36, enter: UInt16 = 76, tab: UInt16 = 48, escape: UInt16 = 53
    }

    private func handleKey(_ event: NSEvent) -> Bool {
        // What is typed now would go away with the text that is being saved.
        if model.isSaving, event.keyCode != Key.escape { return true }
        if event.modifierFlags.contains(.command) { return false }
        let field = window.panel.firstResponder as? NSTextView
        // While a word is being composed, as in Japanese, these keys belong to that.
        if field?.hasMarkedText() == true { return false }
        switch event.keyCode {
        case Key.escape: window.close()
        case Key.return, Key.enter:
            if event.modifierFlags.isDisjoint(with: [.shift, .option]) { save() } else { field?.insertNewlineIgnoringFieldEditor(nil) }
        case Key.tab: model.kind = model.kind == .note ? .task : .note
        default: return false
        }
        return true
    }
}
