import AppKit
import ApplicationServices
import UnderlayCore

/// Reacts, replies, edits and hides alerts in the Messages app through Accessibility, as there is no other way. Messages offers a command for each
/// reaction on every text in its window (the six, the emoji used lately, Add Emoji as Tapback for any other, and Reply…), and Hide Alerts or
/// Show Alerts on each conversation in its list. They work while it is hidden. For an edit, a reply or an emoji it doesn't list, it has to come
/// to the front for a moment. The names are those of Messages in English (macOS 26), the only language this works in so far.
struct MessagesControl: MessageChanging {
    func react(_ kind: MessageReaction.Kind, to place: MessagePlace) async throws(MessageChangeError) {
        guard let command = kind.command else { throw .notOffered }
        if case .emoji(let emoji) = kind {
            return try await perform { window throws(MessageChangeError) in try window.react(emoji, on: place) }
        }
        try await perform { window throws(MessageChangeError) in try window.press(command, on: place) }
    }

    func reply(_ text: String, to place: MessagePlace) async throws(MessageChangeError) {
        try await perform { window throws(MessageChangeError) in try window.reply(text, to: place) }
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

    static let replyCommand = "Reply…", addEmojiCommand = "Add Emoji as Tapback", replyPlaceholder = "Reply"

    /// Opens the conversation there if it isn't.
    func press(_ command: String, on place: MessagePlace) throws(MessageChangeError) {
        let text = try locate(place)
        guard let action = action(command, of: text) else { throw .notOffered }
        guard AXUIElementPerformAction(text, action as CFString) == .success else { throw .failed }
    }

    /// An emoji that Messages lists itself, those used lately, is pressed like the six, while Messages stays hidden. Any other is chosen in the
    /// picker that Add Emoji as Tapback opens: Messages comes to the front and the emoji is typed, which the picker takes as the choice.
    /// Typing never sends a text, as Return isn't pressed. If the picker didn't open and the emoji went into the field to write in, it is
    /// taken out again.
    func react(_ emoji: String, on place: MessagePlace) throws(MessageChangeError) {
        let listed = try locate(place)
        if let action = actions(of: listed).first(where: { EmojiCatalog.same(Self.name(of: $0), emoji) }) {
            guard AXUIElementPerformAction(listed, action as CFString) == .success else { throw .failed }
            return
        }
        // CGEvent takes no more than 20 UTF-16 units.
        guard action(Self.addEmojiCommand, of: listed) != nil, emoji.utf16.count <= 20 else { throw .notOffered }
        try comeToFront()
        // Messages builds its window anew when it comes to the front, so nothing found before that is used.
        guard let text = wait(3, { find(place) }), let action = action(Self.addEmojiCommand, of: text) else { throw .notFound }
        let drafts = fieldValues()
        guard AXUIElementPerformAction(text, action as CFString) == .success else { throw .failed }
        Thread.sleep(forTimeInterval: 0.6)
        type(text: emoji)
        Thread.sleep(forTimeInterval: 0.5)
        var wentAstray = false
        for (field, now) in fieldValues() {
            guard let was = drafts.first(where: { CFEqual($0.field, field) })?.value, was != now else { continue }
            AXUIElementSetAttributeValue(field, kAXValueAttribute as CFString, was as CFString)
            wentAstray = true
        }
        if wentAstray { throw .failed }
    }

    /// Reply… opens a field of Messages' own for the answer, which says "Reply" while it is empty. As for an edit, Messages only sends what was
    /// typed, so after the text is set a letter is typed and deleted; then Return sends it. Until Return, anything that fails takes the field
    /// away again with nothing sent. `.unconfirmed` only after Return.
    func reply(_ text: String, to place: MessagePlace) throws(MessageChangeError) {
        try comeToFront()
        var bubble = wait(3) { find(place) }
        if bubble == nil {
            open(place)
            bubble = wait(6) { find(place) }
        }
        guard let bubble else { throw .notFound }
        guard let action = action(Self.replyCommand, of: bubble) else { throw .notOffered }
        // A text the user left waiting in Messages would be mixed with it.
        if fieldValues().contains(where: { !$0.value.isEmpty && string($0.field, kAXIdentifierAttribute) == "messageBodyField" }) { throw .busy }
        guard AXUIElementPerformAction(bubble, action as CFString) == .success else { throw .failed }
        var mayBeSent = false
        defer { if !mayBeSent { cancelReply() } }
        guard let field = wait(3, { replying("") }) else { throw .failed }
        AXUIElementSetAttributeValue(field, kAXValueAttribute as CFString, text as CFString)
        guard let field = wait(1, { replying(text) }) else { throw .failed }
        var end = CFRange(location: text.utf16.count, length: 0)
        if let range = AXValueCreate(.cfRange, &end) { AXUIElementSetAttributeValue(field, kAXSelectedTextRangeAttribute as CFString, range) }
        type("x")
        guard wait(1.5, { replying(text + "x") }) != nil else { throw .failed }
        type(nil)
        guard wait(1.5, { replying(text) }) != nil else { throw .failed }
        mayBeSent = true
        key(36, "\r")
        // The field empties or goes once it is sent.
        guard wait(5, { replyField(text) == nil ? true : nil }) != nil else { throw .unconfirmed }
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

    private func locate(_ place: MessagePlace) throws(MessageChangeError) -> AXUIElement {
        if let text = find(place) { return text }
        open(place)
        guard let text = wait(6, { find(place) }) else { throw .notFound }
        return text
    }

    private func action(_ command: String, of element: AXUIElement) -> String? { actions(of: element).first { $0.hasPrefix("Name:\(command)\n") } }

    /// "Name:👍\nTarget:…" gives "👍".
    private static func name(of action: String) -> String {
        guard action.hasPrefix("Name:") else { return "" }
        return String(action.dropFirst(5).prefix { $0 != "\n" })
    }

    private func comeToFront() throws(MessageChangeError) {
        app.unhide()
        app.activate()
        guard wait(3, { app.isActive ? true : nil }) != nil else { throw .failed }
    }

    /// The fields to write in and what is in them.
    private func fieldValues() -> [(field: AXUIElement, value: String)] {
        var found: [(AXUIElement, String)] = []
        walk { element, _ in
            let role = string(element, kAXRoleAttribute)
            guard role == kAXTextFieldRole || role == kAXTextAreaRole, string(element, kAXIdentifierAttribute) != "CKBalloonTextView",
                  string(element, kAXSubroleAttribute) != kAXSearchFieldSubrole else { return }
            found.append((element, string(element, kAXValueAttribute)))
        }
        return found
    }

    /// The field for a reply holding `text`, or any text if nil.
    private func replyField(_ text: String?) -> AXUIElement? {
        first { element in
            let role = string(element, kAXRoleAttribute)
            return (role == kAXTextFieldRole || role == kAXTextAreaRole) && string(element, kAXPlaceholderValueAttribute) == Self.replyPlaceholder
                && text.map { string(element, kAXValueAttribute) == $0 } ?? true
        }
    }

    /// The same, if what is typed now goes there.
    private func replying(_ text: String) -> AXUIElement? {
        guard app.isActive, let field = replyField(text) else { return nil }
        if value(field, kAXFocusedAttribute) as? Bool == true { return field }
        AXUIElementSetAttributeValue(field, kAXFocusedAttribute as CFString, kCFBooleanTrue)
        return nil
    }

    /// Empties the field and leaves the reply with Esc, so nothing of it is sent later.
    private func cancelReply() {
        guard let field = replyField(nil) else { return }
        AXUIElementSetAttributeValue(field, kAXValueAttribute as CFString, "" as CFString)
        key(53, nil)
    }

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

    /// A whole emoji at once, only to Messages.
    private func type(text: String) {
        for isDown in [true, false] {
            guard let event = CGEvent(keyboardEventSource: nil, virtualKey: 0, keyDown: isDown) else { continue }
            event.keyboardSetUnicodeString(stringLength: text.utf16.count, unicodeString: Array(text.utf16))
            event.flags = []
            event.postToPid(app.processIdentifier)
        }
    }

    /// Return is 36, Esc 53.
    private func key(_ code: CGKeyCode, _ character: String?) {
        for isDown in [true, false] {
            guard let event = CGEvent(keyboardEventSource: nil, virtualKey: code, keyDown: isDown) else { continue }
            if let character { event.keyboardSetUnicodeString(stringLength: character.utf16.count, unicodeString: Array(character.utf16)) }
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
        case .busy: "Messages has a text of yours waiting in this conversation. Send or delete it there first, so the reply isn’t mixed with it."
        case .notThreaded: "Messages sent your answer as a text of its own, not as a reply in the thread."
        }
    }
}
