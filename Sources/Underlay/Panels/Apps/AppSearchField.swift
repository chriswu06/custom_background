import AppKit
import SwiftUI
import UnderlayCore

/// A list that the field searches.
@MainActor
protocol SearchedList: AnyObject {
    var query: String { get set }
    func moveSelection(byRows rows: Int)
    /// False if nothing is selected.
    @discardableResult func openSelection() -> Bool
}

/// The search field. While it has the keyboard, ↑ ↓ and Return still work on the results.
final class AppSearchField: NSSearchField, NSSearchFieldDelegate {
    private var library: (any SearchedList)?

    func connect(to library: any SearchedList, label: String) {
        self.library = library
        placeholderString = "Search"
        setAccessibilityLabel(label)
        sendsSearchStringImmediately = true
        delegate = self
        // Also sent by the button that clears the field.
        target = self
        action = #selector(textChanged)
    }

    @objc private func textChanged() { library?.query = stringValue }

    func controlTextDidChange(_ notification: Notification) { textChanged() }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy command: Selector) -> Bool {
        switch command {
        case #selector(moveUp(_:)): library?.moveSelection(byRows: -1)
        case #selector(moveDown(_:)): library?.moveSelection(byRows: 1)
        case #selector(insertNewline(_:)): library?.openSelection()
        case #selector(cancelOperation(_:)):
            // The first Esc clears the text, the next one gives up the keyboard.
            if stringValue.isEmpty {
                window?.makeFirstResponder(nil)
            } else {
                stringValue = ""
                textChanged()
            }
        default: return false
        }
        return true
    }
}

/// Shows the panel's one search field.
struct AppSearchFieldView: NSViewRepresentable {
    let field: AppSearchField
    let query: String

    func makeNSView(context: Context) -> AppSearchField { field }

    /// The library clears the search after opening an app.
    func updateNSView(_ field: AppSearchField, context: Context) {
        if field.stringValue != query { field.stringValue = query }
    }
}
