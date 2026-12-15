import AppKit
import SwiftUI
import UnderlayCore

/// Lets the panel reach the text view.
@MainActor
final class JournalEditorLink {
    fileprivate(set) weak var textView: JournalTextView?

    /// Puts the cursor at the end of the entry.
    func focus() {
        guard let textView else { return }
        textView.window?.makeFirstResponder(textView)
        textView.setSelectedRange(NSRange(location: (textView.string as NSString).length, length: 0))
        textView.scrollRangeToVisible(textView.selectedRange())
    }
}

/// The entry as plain text with light Markdown styling. The view holds what is typed; the store gets a
/// copy with every change, and its own version is taken over only when `revision` goes up.
struct JournalEditor: NSViewRepresentable {
    let store: JournalStore
    let revision: Int
    let link: JournalEditorLink
    let label: String
    let prompt: String

    func makeCoordinator() -> Coordinator { Coordinator(store) }

    func makeNSView(context: Context) -> NSScrollView {
        let view = JournalTextView.make()
        view.delegate = context.coordinator
        view.textStorage?.delegate = context.coordinator
        link.textView = view
        let scroll = NSScrollView()
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.documentView = view
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        guard let view = scroll.documentView as? JournalTextView else { return }
        view.prompt = prompt
        view.setAccessibilityLabel(label)
        if context.coordinator.revision != revision { context.coordinator.load(store.text, revision: revision, into: view) }
    }

    @MainActor final class Coordinator: NSObject, NSTextViewDelegate, @preconcurrency NSTextStorageDelegate {
        private let store: JournalStore
        private(set) var revision = -1
        private var isLoading = false
        private var undo = UndoManager()

        init(_ store: JournalStore) { self.store = store }

        func load(_ text: String, revision: Int, into view: JournalTextView) {
            isLoading = true
            view.breakUndoCoalescing()
            if view.hasMarkedText() { view.inputContext?.discardMarkedText() }
            view.string = text
            isLoading = false
            self.revision = revision
            undo = UndoManager() // ⌘Z must never bring another day's text into this one
            view.setSelectedRange(NSRange(location: (text as NSString).length, length: 0))
            view.scrollToBeginningOfDocument(nil)
            view.needsDisplay = true
        }

        func undoManager(for view: NSTextView) -> UndoManager? { undo }

        func textDidChange(_ notification: Notification) {
            guard !isLoading, let view = notification.object as? NSTextView else { return }
            view.needsDisplay = true // the prompt comes or goes
            store.setText(view.string, revision: revision)
        }

        func textView(_ view: NSTextView, shouldChangeTypingAttributes old: [String: Any],
                      toAttributes new: [NSAttributedString.Key: Any]) -> [NSAttributedString.Key: Any] {
            JournalLook.body // not the look of the heading before the cursor
        }

        /// Changes how the edited lines look, never what they say.
        func textStorage(_ storage: NSTextStorage, didProcessEditing edited: NSTextStorageEditActions,
                         range: NSRange, changeInLength delta: Int) {
            guard edited.contains(.editedCharacters) else { return }
            JournalLook.apply(to: storage, around: range)
        }
    }
}

/// Fonts and colors of the entry.
@MainActor
enum JournalLook {
    private static let size: CGFloat = 15
    private static let mark = NSColor.soft(0.45)

    /// The system's serif, New York: a journal is for reading back, not a form to fill in.
    static func serif(_ size: CGFloat, weight: NSFont.Weight = .regular) -> NSFont {
        let font = NSFont.systemFont(ofSize: size, weight: weight)
        return font.fontDescriptor.withDesign(.serif).flatMap { NSFont(descriptor: $0, size: size) } ?? font
    }

    static let body: [NSAttributedString.Key: Any] = [
        .font: serif(size), .foregroundColor: NSColor.labelColor, .paragraphStyle: paragraph(indent: 0),
    ]

    /// `indent` is where a list item's following lines start.
    private static func paragraph(indent: CGFloat) -> NSParagraphStyle {
        let style = NSMutableParagraphStyle()
        style.lineSpacing = 5
        style.headIndent = indent
        return style
    }

    static func apply(to storage: NSTextStorage, around range: NSRange) {
        let text = storage.string as NSString
        let lines = text.paragraphRange(for: range)
        storage.setAttributes(body, range: lines)
        text.enumerateSubstrings(in: lines, options: .byParagraphs) { line, lineRange, _, _ in
            MainActor.assumeIsolated {
                guard let line, !line.isEmpty else { return }
                style(line, at: lineRange, in: storage)
            }
        }
    }

    private static func style(_ line: String, at place: NSRange, in storage: NSTextStorage) {
        func change(_ range: NSRange, _ trait: NSFontTraitMask) {
            storage.enumerateAttribute(.font, in: range) { font, part, _ in
                guard let font = font as? NSFont else { return }
                storage.addAttribute(.font, value: NSFontManager.shared.convert(font, toHaveTrait: trait), range: part)
            }
        }
        for found in journalStyles(in: line) {
            let range = NSRange(location: place.location + found.range.location, length: found.range.length)
            switch found.kind {
            case .heading(let level):
                let scale: CGFloat = switch level { case 1: 1.5; case 2: 1.25; default: 1.1 }
                storage.addAttribute(.font, value: serif((size * scale).rounded(), weight: .semibold), range: range)
            case .bold: change(range, .boldFontMask)
            case .italic: change(range, .italicFontMask)
            case .mark: storage.addAttribute(.foregroundColor, value: mark, range: range)
            case .listMarker:
                storage.addAttribute(.foregroundColor, value: mark, range: range)
                let width = storage.attributedSubstring(from: range).size().width
                storage.addAttribute(.paragraphStyle, value: paragraph(indent: width), range: place)
            }
        }
    }
}
