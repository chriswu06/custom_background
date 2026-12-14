import AppKit
import UnderlayCore

/// The questions asked before a write. They are alerts rather than SwiftUI dialogs because the
/// popover that starts them closes as soon as another window takes focus. Nil means Cancel.
/// Call them from an event handler, not from a `Task`: a modal alert stalls the main queue there.
@MainActor
enum Prompts {
    static func recurrenceScope(title: String) -> RecurrenceScope? {
        switch ask(title, message: "This event repeats.", buttons: ["This event", "All events", "Cancel"]) {
        case 0: .thisEvent
        case 1: .allEvents
        default: nil
        }
    }

    static func sendUpdates(title: String) -> SendUpdates? {
        switch ask(title, message: "", buttons: ["Send", "Don't send", "Cancel"]) {
        case 0: .all
        case 1: SendUpdates.none
        default: nil
        }
    }

    static func deleteAssignedTask() -> Bool {
        ask("Delete this assigned task?", message: "The original in Google Docs or Chat is deleted too.",
            buttons: ["Delete", "Cancel"]) == 0
    }

    static func clearClipboardHistory(count: Int) -> Bool {
        ask("Clear the clipboard history?", message: count == 1 ? "1 item will be deleted for good." : "\(count) items will be deleted for good.",
            buttons: ["Clear All", "Cancel"]) == 0
    }

    static func stopScreenTime() -> Bool {
        ask("Stop counting?", message: "The times of today and yesterday are deleted. Turning the panel off in Settings only pauses the count.",
            buttons: ["Stop and Delete", "Cancel"]) == 0
    }

    /// Whether to go on although `work` ends with it.
    static func endWork(title: String, work: [String], button: String) -> Bool {
        ask(title, message: work.joined(separator: "\n"), buttons: [button, "Cancel"]) == 0
    }

    /// The index of the clicked button.
    private static func ask(_ title: String, message: String, buttons: [String]) -> Int {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = message
        buttons.forEach { alert.addButton(withTitle: $0) }
        alert.window.level = .modalPanel
        NSApp.activate()
        return alert.runModal().rawValue - NSApplication.ModalResponse.alertFirstButtonReturn.rawValue
    }
}
