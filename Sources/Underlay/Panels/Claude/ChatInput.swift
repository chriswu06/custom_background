import AppKit
import SwiftUI

/// A text field that grows with its text. Return sends, ⇧Return starts a new line.
struct ChatInput: NSViewRepresentable {
    @Binding var text: String
    let placeholder: String
    let submit: () -> Void
    /// Takes files and pictures that are pasted. Without it they are ignored, and dropped files write their path.
    var attach: (([URL]) -> Void)?
    /// Gets the view that takes the keyboard.
    let register: (NSTextView) -> Void

    private static let heights: ClosedRange<CGFloat> = 17...140

    func makeCoordinator() -> Coordinator { Coordinator(text: $text) }

    func makeNSView(context: Context) -> NSScrollView {
        let view = InputTextView(frame: .zero)
        view.isRichText = false
        view.allowsUndo = true
        view.font = .systemFont(ofSize: NSFont.systemFontSize)
        view.drawsBackground = false
        view.textContainerInset = .zero
        view.textContainer?.lineFragmentPadding = 0
        view.textContainer?.widthTracksTextView = true
        view.isVerticallyResizable = true
        view.maxSize = CGSize(width: CGFloat.greatestFiniteMagnitude, height: .greatestFiniteMagnitude)
        view.autoresizingMask = .width
        // Claude reads code too, where curly quotes are wrong.
        view.isAutomaticQuoteSubstitutionEnabled = false
        view.isAutomaticDashSubstitutionEnabled = false
        view.delegate = context.coordinator
        view.placeholder = placeholder
        view.setAccessibilityLabel(placeholder)
        let scroll = NSScrollView()
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.documentView = view
        register(view)
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        guard let view = scroll.documentView as? InputTextView else { return }
        context.coordinator.text = $text
        view.submit = submit
        view.attach = attach
        if view.placeholder != placeholder {
            view.placeholder = placeholder
            view.setAccessibilityLabel(placeholder)
            view.needsDisplay = true
        }
        if view.string != text {
            view.string = text
            view.undoManager?.removeAllActions(withTarget: view)
            view.needsDisplay = true
        }
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView: NSScrollView, context: Context) -> CGSize? {
        guard let width = proposal.width, width.isFinite, width > 0, let font = (nsView.documentView as? NSTextView)?.font else { return nil }
        let measured = (text + (text.hasSuffix("\n") || text.isEmpty ? " " : "") as NSString)
            .boundingRect(with: CGSize(width: width, height: .greatestFiniteMagnitude), options: .usesLineFragmentOrigin,
                          attributes: [.font: font])
        return CGSize(width: width, height: min(max(ceil(measured.height), Self.heights.lowerBound), Self.heights.upperBound))
    }

    final class Coordinator: NSObject, NSTextViewDelegate {
        var text: Binding<String>

        init(text: Binding<String>) { self.text = text }

        func textDidChange(_ notification: Notification) {
            guard let view = notification.object as? NSTextView else { return }
            text.wrappedValue = view.string
            view.needsDisplay = true // the placeholder
        }
    }
}

private final class InputTextView: NSTextView {
    var submit: () -> Void = {}
    var placeholder = ""
    var attach: (([URL]) -> Void)? { didSet { updateDragTypeRegistration() } }

    /// With `attach`, drops are for the view around this one.
    override func updateDragTypeRegistration() { if attach == nil { super.updateDragTypeRegistration() } else { unregisterDraggedTypes() } }

    override func paste(_ sender: Any?) {
        let files = attach == nil ? [] : PastedFiles.files(on: .general)
        if files.isEmpty { super.paste(sender) } else { attach?(files) }
    }

    /// Paste is off while the clipboard has only a picture, as this takes plain text.
    override func validateUserInterfaceItem(_ item: any NSValidatedUserInterfaceItem) -> Bool {
        if item.action == #selector(paste(_:)), attach != nil, PastedFiles.hasFiles(on: .general) { return true }
        return super.validateUserInterfaceItem(item)
    }

    override func keyDown(with event: NSEvent) {
        let isReturn = event.keyCode == 36 || event.keyCode == 76
        // While an input method is open, Return belongs to it.
        guard isReturn, !hasMarkedText() else { return super.keyDown(with: event) }
        if event.modifierFlags.contains(.shift) { insertNewlineIgnoringFieldEditor(nil) } else { submit() }
    }

    /// Esc only gives up the keyboard. The text view's own answer to it is a list of completions.
    override func cancelOperation(_ sender: Any?) { window?.makeFirstResponder(nil) }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        guard string.isEmpty, !hasMarkedText() else { return }
        (placeholder as NSString).draw(at: .zero, withAttributes: [
            .font: font ?? .systemFont(ofSize: NSFont.systemFontSize), .foregroundColor: NSColor.soft(0.4)])
    }
}
