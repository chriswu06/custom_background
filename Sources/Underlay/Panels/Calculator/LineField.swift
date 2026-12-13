import AppKit
import SwiftUI
import UnderlayCore

/// Puts the keyboard into the calculator's lines, and types for the keypad.
@MainActor @Observable
final class LineKeyboard {
    /// The line being typed in.
    private(set) var current: UUID?
    /// The line the user was in last. Not any line that had the keyboard: a window that opens gives it to the first.
    @ObservationIgnored fileprivate var last: UUID?
    /// A line that was just added has no field yet.
    @ObservationIgnored private var waiting: UUID?
    @ObservationIgnored private let fields = NSMapTable<NSUUID, LineTextField>.strongToWeakObjects()

    /// All lines share it. The window's own one would turn "--" into a dash.
    @ObservationIgnored fileprivate let editor: NSTextView = {
        let editor = NSTextView()
        editor.isFieldEditor = true
        editor.allowsUndo = true
        editor.isRichText = false
        editor.isAutomaticDashSubstitutionEnabled = false
        editor.isAutomaticQuoteSubstitutionEnabled = false
        editor.isAutomaticTextReplacementEnabled = false
        editor.isAutomaticSpellingCorrectionEnabled = false
        editor.isAutomaticTextCompletionEnabled = false
        editor.isContinuousSpellCheckingEnabled = false
        editor.isGrammarCheckingEnabled = false
        editor.inlinePredictionType = .no
        return editor
    }()

    /// Goes on typing at the end of this line.
    func focus(_ id: UUID) {
        guard let field = fields.object(forKey: id as NSUUID), let window = field.window else {
            waiting = id
            return
        }
        waiting = nil
        last = id
        guard window.makeFirstResponder(field) else { return }
        field.currentEditor()?.selectedRange = NSRange(location: field.stringValue.utf16.count, length: 0)
    }

    /// From the keypad. Without a line in use, types in the last one used.
    func type(_ text: String, in model: CalculatorModel) {
        editor(in: model)?.insertText(text, replacementRange: NSRange(location: NSNotFound, length: 0))
    }

    func perform(_ command: Selector, in model: CalculatorModel) { editor(in: model)?.doCommand(by: command) }

    private func editor(in model: CalculatorModel) -> NSTextView? {
        if current == nil {
            let line = last.flatMap { last in model.lines.first { $0.id == last } } ?? model.lines.last
            if let line { focus(line.id) }
        }
        return current == nil ? nil : editor
    }

    fileprivate func add(_ field: LineTextField) {
        fields.setObject(field, forKey: field.line as NSUUID)
        // Not at once: SwiftUI is still putting the field in place.
        if waiting == field.line { Task { if self.waiting == field.line { focus(field.line) } } }
    }

    fileprivate func began(_ id: UUID) { current = id }
    fileprivate func ended(_ id: UUID) { if current == id { current = nil } }
}

/// The text of one line.
struct LineField: NSViewRepresentable {
    let line: CalculatorLine
    let model: CalculatorModel
    let keyboard: LineKeyboard

    func makeNSView(context: Context) -> LineTextField {
        let field = LineTextField(line: line.id, keyboard: keyboard)
        field.delegate = context.coordinator
        field.placeholderString = "Type math"
        return field
    }

    func updateNSView(_ field: LineTextField, context: Context) {
        context.coordinator.field = self
        // VoiceOver reads the text itself as the value.
        let result = model.message(of: line.id) ?? model.answer(of: line.id).map { "answer \($0)" }
        field.setAccessibilityLabel(["Line", result].compactMap { $0 }.joined(separator: ", "))
        guard field.stringValue != line.text else { return }
        field.stringValue = line.text
        field.currentEditor()?.selectedRange = NSRange(location: line.text.utf16.count, length: 0)
    }

    func makeCoordinator() -> Coordinator { Coordinator(field: self) }

    @MainActor
    final class Coordinator: NSObject, NSTextFieldDelegate {
        var field: LineField

        init(field: LineField) { self.field = field }

        private var id: UUID { field.line.id }

        func controlTextDidChange(_ notification: Notification) {
            guard let control = notification.object as? NSTextField else { return }
            field.keyboard.last = id
            field.model.setText(control.stringValue, of: id)
        }

        func controlTextDidEndEditing(_ notification: Notification) { field.keyboard.ended(id) }

        func control(_ control: NSControl, textView: NSTextView, doCommandBy command: Selector) -> Bool {
            let (model, keyboard) = (field.model, field.keyboard)
            switch command {
            case #selector(NSResponder.insertNewline(_:)):
                keyboard.focus(model.insertLine(after: id))
            case #selector(NSResponder.deleteBackward(_:)):
                guard let next = model.removeIfEmpty(id) else { return false }
                keyboard.focus(next)
            case #selector(NSResponder.moveUp(_:)), #selector(NSResponder.insertBacktab(_:)):
                if let next = model.line(-1, from: id) { keyboard.focus(next) }
            case #selector(NSResponder.moveDown(_:)), #selector(NSResponder.insertTab(_:)):
                if let next = model.line(1, from: id) { keyboard.focus(next) }
            case #selector(NSResponder.cancelOperation(_:)):
                control.window?.makeFirstResponder(nil)
            default:
                return false
            }
            return true
        }
    }
}

final class LineTextField: NSTextField {
    let line: UUID
    fileprivate let keyboard: LineKeyboard

    init(line: UUID, keyboard: LineKeyboard) {
        self.line = line
        self.keyboard = keyboard
        super.init(frame: .zero)
        let cell = LineCell(textCell: "")
        cell.keyboard = keyboard
        self.cell = cell
        isEditable = true
        isSelectable = true
        isBordered = false
        drawsBackground = false
        focusRingType = .none
        font = .systemFont(ofSize: 15)
        usesSingleLineMode = true
        cell.isScrollable = true
        cell.wraps = false
        setContentHuggingPriority(.defaultLow, for: .horizontal)
        setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("not used") }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window != nil { keyboard.add(self) }
    }

    override func mouseDown(with event: NSEvent) {
        keyboard.last = line
        super.mouseDown(with: event)
    }

    override func becomeFirstResponder() -> Bool {
        guard super.becomeFirstResponder() else { return false }
        keyboard.began(line)
        return true
    }
}

private final class LineCell: NSTextFieldCell {
    weak var keyboard: LineKeyboard?

    override func fieldEditor(for controlView: NSView) -> NSTextView? {
        MainActor.assumeIsolated { keyboard?.editor }
    }
}
