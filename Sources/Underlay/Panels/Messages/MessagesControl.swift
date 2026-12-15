import AppKit
import ApplicationServices
import UnderlayCore

/// Reacts, edits and hides alerts in the Messages app through Accessibility, as there is no other way. Messages offers a command for each
/// reaction on every text in its window, and Hide Alerts or Show Alerts on each conversation in its list. They work while it is hidden.
/// Only for an edit it has to come to the front for a moment.
struct MessagesControl: MessageChanging {
    func react(_ kind: MessageReaction.Kind, to place: MessagePlace) async throws(MessageChangeError) {
        guard let command = kind.command else { throw .notOffered }
        try await perform { window throws(MessageChangeError) in try window.press(command, on: place) }
    }

    func edit(_ place: MessagePlace, to text: String) async throws(MessageChangeError) {
        try await perform { window throws(MessageChangeError) in
            try window.press("Edit", on: place)
            try window.write(text, insteadOf: place.text)
        }
    }

    func setAlerts(hidden: Bool, showing place: MessagePlace) async throws(MessageChangeError) {
        try await perform { window throws(MessageChangeError) in try window.setAlerts(hidden: hidden, showing: place) }
    }

    private static let queue = DispatchQueue(label: "MessagesControl", qos: .userInitiated)

    private func perform(_ work: @escaping @Sendable (MessagesWindow) throws(MessageChangeError) -> Void) async throws(MessageChangeError) {
        // macOS shows its own question the first time.
        guard AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary) else { throw .notPermitted }
        if Self.messages == nil {
            do throws(MessageSendingError) { try await MessagesApp.open(hidden: true) } catch { throw .notAvailable }
        }
        guard let messages = Self.messages else { throw .notAvailable }
        let wasHidden = messages.isHidden, previous = NSWorkspace.shared.frontmostApplication
        // The window answers slowly at times, so this waits on a thread of its own.
        let result = await withCheckedContinuation { (done: CheckedContinuation<Result<Void, MessageChangeError>, Never>) in
            Self.queue.async {
                do throws(MessageChangeError) {
                    try work(MessagesWindow(app: messages))
                    done.resume(returning: .success(()))
                } catch { done.resume(returning: .failure(error)) }
            }
        }
        // Back to how the user had it.
        if wasHidden { messages.hide() }
        if let previous, previous != messages, messages.isActive || wasHidden { previous.activate() }
        try result.get()
    }

    private static var messages: NSRunningApplication? { NSRunningApplication.runningApplications(withBundleIdentifier: MessagesAppEvents.bundleID).first }
}

/// What Messages has on screen, or would have if it weren't hidden. Each call waits for the app, so never on the main thread.
private struct MessagesWindow {
    let app: NSRunningApplication
    private let element: AXUIElement

    init(app: NSRunningApplication) {
        self.app = app
        element = AXUIElementCreateApplication(app.processIdentifier)
        AXUIElementSetMessagingTimeout(element, 3)
    }

    /// Opens the conversation there if it isn't.
    func press(_ command: String, on place: MessagePlace) throws(MessageChangeError) {
        var text = find(place)
        if text == nil {
            open(place)
            text = wait(6) { find(place) }
        }
        guard let text else { throw .notFound }
        guard let action = actions(of: text).first(where: { $0.hasPrefix("Name:\(command)\n") }) else { throw .notOffered }
        guard AXUIElementPerformAction(text, action as CFString) == .success else { throw .failed }
    }

    /// On the conversation that is selected in the list, once its text at `place` is in view: so it is the right one.
    func setAlerts(hidden: Bool, showing place: MessagePlace) throws(MessageChangeError) {
        if find(place) == nil {
            open(place)
            guard wait(6, { find(place) }) != nil else { throw .notFound }
        }
        var rows: [AXUIElement] = []
        walk { element, parent in
            guard let parent, string(parent, kAXIdentifierAttribute) == "ConversationList", value(element, kAXSelectedAttribute) as? Bool == true else { return }
            rows.append(element)
        }
        guard rows.count == 1, let row = rows.first else { throw .notFound }
        let names = actions(of: row)
        let command = hidden ? "Hide Alerts" : "Show Alerts", opposite = hidden ? "Show Alerts" : "Hide Alerts"
        guard let action = names.first(where: { $0.hasPrefix("Name:\(command)\n") }) else {
            // Already so.
            if names.contains(where: { $0.hasPrefix("Name:\(opposite)\n") }) { return }
            throw .notOffered
        }
        guard AXUIElementPerformAction(row, action as CFString) == .success else { throw .failed }
    }

    /// In the field that Messages opens for an edit. It only sends what was typed, so after the text is set a letter is typed and deleted.
    func write(_ text: String, insteadOf old: String) throws(MessageChangeError) {
        guard wait(3, { editor(old) }) != nil else { throw .failed }
        var isDone = false
        defer { if !isDone, let button = button("Cancel edit") { press(button) } }
        app.unhide()
        app.activate()
        // Messages builds its window anew when it comes to the front, so nothing found before that is used.
        guard let field = wait(3, { ready(old) }) else { throw .failed }
        AXUIElementSetAttributeValue(field, kAXValueAttribute as CFString, text as CFString)
        guard let field = wait(1, { ready(text) }) else { throw .failed }
        var end = CFRange(location: text.utf16.count, length: 0)
        if let range = AXValueCreate(.cfRange, &end) { AXUIElementSetAttributeValue(field, kAXSelectedTextRangeAttribute as CFString, range) }
        type("x")
        guard wait(1.5, { ready(text + "x") }) != nil else { throw .failed }
        type(nil)
        guard wait(1.5, { ready(text) }) != nil, let send = button("Send edit") else { throw .failed }
        press(send)
        guard wait(3, { editor(text) == nil ? true : nil }) != nil else { throw .failed }
        isDone = true
    }

    // MARK: Private

    /// Shows the conversation with the text in view, without bringing Messages to the front.
    private func open(_ place: MessagePlace) {
        guard let link = URL(string: "sms://open?message-guid=\(place.id)"), let path = app.bundleURL else { return }
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = false
        configuration.addsToRecentItems = false
        let opened = DispatchSemaphore(value: 0)
        NSWorkspace.shared.open([link], withApplicationAt: path, configuration: configuration) { _, _ in opened.signal() }
        _ = opened.wait(timeout: .now() + 5)
    }

    private func find(_ place: MessagePlace) -> AXUIElement? {
        var texts: [(element: AXUIElement, seen: MessagePlace.Seen, top: CGFloat)] = []
        walk { element, parent in
            guard string(element, kAXRoleAttribute) == kAXTextAreaRole, string(element, kAXIdentifierAttribute) == "CKBalloonTextView", let parent else { return }
            texts.append((element, .init(text: string(element, kAXValueAttribute), label: string(parent, kAXDescriptionAttribute)), top(of: element)))
        }
        texts.sort { $0.top < $1.top }
        return place.find(in: texts.map(\.seen)).map { texts[$0].element }
    }

    /// The field of the edit, while that is open.
    private func editor(_ text: String) -> AXUIElement? {
        guard button("Send edit") != nil else { return nil }
        return first { string($0, kAXRoleAttribute) == kAXTextFieldRole && string($0, kAXValueAttribute) == text }
    }

    /// The same, if what is typed now goes there.
    private func ready(_ text: String) -> AXUIElement? {
        guard app.isActive, let field = editor(text) else { return nil }
        if value(field, kAXFocusedAttribute) as? Bool == true { return field }
        AXUIElementSetAttributeValue(field, kAXFocusedAttribute as CFString, kCFBooleanTrue)
        return nil
    }

    private func button(_ label: String) -> AXUIElement? { first { string($0, kAXRoleAttribute) == kAXButtonRole && string($0, kAXDescriptionAttribute) == label } }

    private func first(_ fits: (AXUIElement) -> Bool) -> AXUIElement? {
        var found: AXUIElement?
        walk { element, _ in if found == nil, fits(element) { found = element } }
        return found
    }

    /// Only to Messages. Nil is the delete key.
    private func type(_ letter: Character?) {
        for isDown in [true, false] {
            guard let event = CGEvent(keyboardEventSource: nil, virtualKey: letter == nil ? 51 : 7, keyDown: isDown) else { continue }
            if let letter { event.keyboardSetUnicodeString(stringLength: String(letter).utf16.count, unicodeString: Array(String(letter).utf16)) }
            event.flags = []
            event.postToPid(app.processIdentifier)
        }
    }

    private func press(_ button: AXUIElement) { AXUIElementPerformAction(button, kAXPressAction as CFString) }

    private func walk(_ visit: (AXUIElement, _ parent: AXUIElement?) -> Void) {
        func go(_ element: AXUIElement, _ parent: AXUIElement?, _ depth: Int) {
            visit(element, parent)
            guard depth < 40 else { return }
            for child in value(element, kAXChildrenAttribute) as? [AXUIElement] ?? [] { go(child, element, depth + 1) }
        }
        for window in value(element, kAXWindowsAttribute) as? [AXUIElement] ?? [] { go(window, nil, 0) }
    }

    private func wait<Found>(_ seconds: Double, _ look: () -> Found?) -> Found? {
        let end = ContinuousClock.now + .seconds(seconds)
        while true {
            if let found = look() { return found }
            guard ContinuousClock.now < end else { return nil }
            Thread.sleep(forTimeInterval: 0.1)
        }
    }

    private func value(_ element: AXUIElement, _ name: String) -> CFTypeRef? {
        var value: CFTypeRef?
        return AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success ? value : nil
    }

    private func string(_ element: AXUIElement, _ name: String) -> String { value(element, name) as? String ?? "" }

    private func top(of element: AXUIElement) -> CGFloat {
        var point = CGPoint.zero
        if let place = value(element, kAXPositionAttribute), CFGetTypeID(place) == AXValueGetTypeID() { AXValueGetValue(place as! AXValue, .cgPoint, &point) }
        return point.y
    }

    private func actions(of element: AXUIElement) -> [String] {
        var names: CFArray?
        return AXUIElementCopyActionNames(element, &names) == .success ? names as? [String] ?? [] : []
    }
}

extension MessageChangeError {
    var advice: String {
        switch self {
        case .notPermitted: "To react, edit and mute, Underlay needs to control the Messages app. Turn it on in System Settings → Privacy & Security → Accessibility, then try again. If it is on there already, choose Ask Again… in Underlay’s Settings → Permissions."
        case .notAvailable: "The Messages app couldn’t be opened."
        case .notFound: "Underlay couldn’t tell for sure which text or conversation this is in Messages, so it changed nothing. Do it in Messages."
        case .notOffered: "Messages doesn’t offer this for this text."
        case .failed: "Messages didn’t do it. Try it in Messages."
        case .unconfirmed: "Messages didn’t confirm it. Look there before you try again."
        }
    }
}
