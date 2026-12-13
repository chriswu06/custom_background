import AppKit
import SwiftUI

/// A text view as tall as its text. SwiftUI's own has a fixed height, and does not say reliably when typing ends.
struct NoteTextEditor: NSViewRepresentable {
    let text: String
    let label: String
    var takesFocus = true
    let onChange: (String) -> Void
    /// ⌘Return.
    let onSubmit: () -> Void
    /// The keyboard went elsewhere.
    var onEnd: () -> Void = {}

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> GrowingTextView {
        // TextKit 1, whose layout can be measured for a given width.
        let view = GrowingTextView(usingTextLayoutManager: false)
        view.delegate = context.coordinator
        view.string = text
        view.font = .preferredFont(forTextStyle: .body)
        view.textColor = .labelColor
        view.drawsBackground = false
        view.isRichText = false
        view.allowsUndo = true
        view.isVerticallyResizable = false
        view.textContainerInset = NSSize(width: 1, height: 4)
        view.textContainer?.widthTracksTextView = true
        view.layoutManager?.usesFontLeading = false // the same line height as when reading
        // Notes can hold code, which these would change.
        view.isAutomaticQuoteSubstitutionEnabled = false
        view.isAutomaticDashSubstitutionEnabled = false
        view.isAutomaticTextReplacementEnabled = false
        view.setAccessibilityLabel(label)
        view.wantsFocus = takesFocus
        view.setSelectedRange(NSRange(location: (text as NSString).length, length: 0))
        return view
    }

    func updateNSView(_ view: GrowingTextView, context: Context) {
        context.coordinator.editor = self
        view.onSubmit = onSubmit
        view.onEnd = onEnd
        if view.string != text { view.string = text } // another tool changed the note
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView: GrowingTextView, context: Context) -> CGSize? {
        guard let width = proposal.width, width.isFinite, width > 0 else { return nil }
        return CGSize(width: width, height: nsView.height(forWidth: width))
    }

    static func dismantleNSView(_ view: GrowingTextView, coordinator: Coordinator) {
        // Whatever took it away has dealt with the text.
        view.onEnd = {}
    }

    @MainActor final class Coordinator: NSObject, NSTextViewDelegate {
        var editor: NoteTextEditor
        /// Its own, so that ⌘Z never reaches a view that is gone.
        private let undo = UndoManager()

        init(_ editor: NoteTextEditor) { self.editor = editor }

        func textDidChange(_ notification: Notification) {
            guard let view = notification.object as? NSTextView else { return }
            editor.onChange(view.string)
        }

        func undoManager(for view: NSTextView) -> UndoManager? { undo }
    }
}

final class GrowingTextView: NSTextView {
    var onSubmit: () -> Void = {}
    var onEnd: () -> Void = {}
    var wantsFocus = false

    func height(forWidth width: CGFloat) -> CGFloat {
        guard let textContainer, let layoutManager else { return 0 }
        if textContainer.size.width != width - textContainerInset.width * 2 {
            setFrameSize(NSSize(width: width, height: frame.height))
        }
        layoutManager.ensureLayout(for: textContainer)
        return ceil(layoutManager.usedRect(for: textContainer).height) + textContainerInset.height * 2
    }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        guard string.isEmpty, let font else { return }
        let origin = NSPoint(x: textContainerInset.width + (textContainer?.lineFragmentPadding ?? 0), y: textContainerInset.height)
        ("Write a note" as NSString).draw(at: origin, withAttributes: [.font: font, .foregroundColor: NSColor.placeholderTextColor])
    }

    override func didChangeText() {
        super.didChangeText()
        needsDisplay = true // the prompt comes or goes
        invalidateIntrinsicContentSize()
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        NotificationCenter.default.removeObserver(self, name: NSWindow.didResignKeyNotification, object: nil)
        guard let window else { return }
        NotificationCenter.default.addObserver(self, selector: #selector(windowLostKeyboard),
                                               name: NSWindow.didResignKeyNotification, object: window)
        guard wantsFocus else { return }
        wantsFocus = false
        // Not while SwiftUI is still putting the view in place.
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.window?.makeFirstResponder(self)
        }
    }

    @objc private func windowLostKeyboard() {
        if window?.firstResponder === self { window?.makeFirstResponder(nil) }
    }

    override func resignFirstResponder() -> Bool {
        guard super.resignFirstResponder() else { return false }
        // Saving takes this view away, which must wait until the window is done with it.
        DispatchQueue.main.async { [onEnd] in onEnd() }
        return true
    }

    /// Where keys with ⌘ arrive first.
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        guard window?.firstResponder === self, isSubmit(event) else { return super.performKeyEquivalent(with: event) }
        onSubmit()
        return true
    }

    override func keyDown(with event: NSEvent) {
        if isSubmit(event) { onSubmit() } else { super.keyDown(with: event) }
    }

    private func isSubmit(_ event: NSEvent) -> Bool {
        [36, 76].contains(event.keyCode) && event.modifierFlags.intersection([.command, .option, .control, .shift]) == .command
    }
}
