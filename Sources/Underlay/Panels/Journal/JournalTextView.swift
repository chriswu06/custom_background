import AppKit

/// A plain text view for private text: everything in macOS that could send a selection to a server or to
/// another app is off. What is left works on this Mac.
final class JournalTextView: NSTextView {
    var prompt = "" { didSet { if prompt != oldValue { needsDisplay = true } } }

    private static let widestLine: CGFloat = 680
    private static let topInset: CGFloat = 8

    static func make() -> JournalTextView {
        // TextKit 1, where styling a line while it is edited is well supported.
        let view = JournalTextView(usingTextLayoutManager: false)
        view.isRichText = false
        view.importsGraphics = false
        view.usesFontPanel = false
        view.allowsUndo = true
        view.drawsBackground = false
        view.font = JournalLook.body[.font] as? NSFont
        view.textColor = .labelColor
        view.typingAttributes = JournalLook.body
        view.isVerticallyResizable = true
        view.isHorizontallyResizable = false
        view.maxSize = CGSize(width: CGFloat.greatestFiniteMagnitude, height: .greatestFiniteMagnitude)
        view.autoresizingMask = .width
        view.textContainer?.widthTracksTextView = true
        view.usesFindBar = true
        view.isIncrementalSearchingEnabled = true
        view.isContinuousSpellCheckingEnabled = true
        if #available(macOS 15, *) { view.writingToolsBehavior = .none }
        view.isAutomaticDataDetectionEnabled = false
        view.isAutomaticLinkDetectionEnabled = false
        view.followSystemSettings()
        for name in [NSSpellChecker.didChangeAutomaticQuoteSubstitutionNotification, NSSpellChecker.didChangeAutomaticDashSubstitutionNotification,
                     NSSpellChecker.didChangeAutomaticTextReplacementNotification, NSSpellChecker.didChangeAutomaticSpellingCorrectionNotification] {
            NotificationCenter.default.addObserver(view, selector: #selector(followSystemSettings), name: name, object: nil)
        }
        return view
    }

    /// System Settings → Keyboard → Text Input.
    @objc private func followSystemSettings() {
        isAutomaticQuoteSubstitutionEnabled = NSSpellChecker.isAutomaticQuoteSubstitutionEnabled
        isAutomaticDashSubstitutionEnabled = NSSpellChecker.isAutomaticDashSubstitutionEnabled
        isAutomaticTextReplacementEnabled = NSSpellChecker.isAutomaticTextReplacementEnabled
        isAutomaticSpellingCorrectionEnabled = NSSpellChecker.isAutomaticSpellingCorrectionEnabled
    }

    // MARK: Look

    /// Keeps lines short enough to read, in the middle of a wide window.
    override func setFrameSize(_ size: NSSize) {
        let inset = NSSize(width: max(20, ((size.width - Self.widestLine) / 2).rounded()), height: Self.topInset)
        if inset != textContainerInset { textContainerInset = inset }
        super.setFrameSize(size)
    }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        guard string.isEmpty, let font else { return }
        let origin = NSPoint(x: textContainerInset.width + (textContainer?.lineFragmentPadding ?? 0), y: textContainerInset.height)
        (prompt as NSString).draw(at: origin, withAttributes: [.font: font, .foregroundColor: NSColor.soft(0.45)])
    }

    // MARK: Keys

    /// Esc only gives up the keyboard. The text view's own answer to it is a list of completions.
    override func cancelOperation(_ sender: Any?) { window?.makeFirstResponder(nil) }

    /// ⌘F, ⌘G and ⇧⌘G. The app has no visible menu that they could come from.
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        let modifiers = event.modifierFlags.intersection([.command, .option, .control, .shift])
        let action: NSTextFinder.Action? = switch (event.charactersIgnoringModifiers?.lowercased(), modifiers) {
        case ("f", .command): .showFindInterface
        case ("g", .command): .nextMatch
        case ("g", [.command, .shift]): .previousMatch
        default: nil
        }
        guard let action, !isHiddenOrHasHiddenAncestor else { return super.performKeyEquivalent(with: event) }
        let sender = NSMenuItem()
        sender.tag = action.rawValue
        performTextFinderAction(sender)
        return true
    }

    // MARK: Private

    /// Look Up asks Siri's servers too.
    override func quickLook(with event: NSEvent) {}

    /// Offers the selection to no service.
    override func validRequestor(forSendType sendType: NSPasteboard.PasteboardType?,
                                 returnType: NSPasteboard.PasteboardType?) -> Any? { nil }

    override func menu(for event: NSEvent) -> NSMenu? {
        let menu = super.menu(for: event)
        menu.map(JournalMenu.keepLocal)
        return menu
    }

    override func willOpenMenu(_ menu: NSMenu, with event: NSEvent) {
        super.willOpenMenu(menu, with: event)
        JournalMenu.keepLocal(menu)
    }
}

/// Takes Look Up, Translate, Search With, Share, Writing Tools, Services and whatever else a new macOS adds
/// out of the text view's menu, by keeping only what is known to stay on this Mac.
@MainActor
enum JournalMenu {
    private static let allowed: Set<Selector> = [
        #selector(NSText.cut(_:)), #selector(NSText.copy(_:)), #selector(NSText.paste(_:)), #selector(NSTextView.pasteAsPlainText(_:)),
        #selector(NSText.delete(_:)), #selector(NSText.selectAll(_:)), Selector(("undo:")), Selector(("redo:")),
        #selector(NSText.showGuessPanel(_:)), #selector(NSText.checkSpelling(_:)),
        #selector(NSTextView.toggleContinuousSpellChecking(_:)), #selector(NSTextView.toggleGrammarChecking(_:)),
        #selector(NSTextView.toggleAutomaticSpellingCorrection(_:)), #selector(NSTextView.orderFrontSubstitutionsPanel(_:)),
        #selector(NSTextView.toggleSmartInsertDelete(_:)), #selector(NSTextView.toggleAutomaticQuoteSubstitution(_:)),
        #selector(NSTextView.toggleAutomaticDashSubstitution(_:)), #selector(NSTextView.toggleAutomaticTextReplacement(_:)),
        #selector(NSResponder.uppercaseWord(_:)), #selector(NSResponder.lowercaseWord(_:)), #selector(NSResponder.capitalizeWord(_:)),
        #selector(NSTextView.startSpeaking(_:)), #selector(NSTextView.stopSpeaking(_:)),
    ]

    static func keepLocal(_ menu: NSMenu) {
        menu.allowsContextMenuPlugIns = false
        for item in menu.items where !item.isSeparatorItem && !isLocal(item) { menu.removeItem(item) }
        // No line at either end, nor two in a row.
        var previousIsLine = true
        for item in menu.items {
            if item.isSeparatorItem, previousIsLine { menu.removeItem(item) } else { previousIsLine = item.isSeparatorItem }
        }
        if let last = menu.items.last, last.isSeparatorItem { menu.removeItem(last) }
    }

    private static func isLocal(_ item: NSMenuItem) -> Bool {
        if let submenu = item.submenu {
            keepLocal(submenu)
            return !submenu.items.isEmpty
        }
        guard let action = item.action else { return false }
        // The guesses for a misspelled word, Ignore Spelling and Learn Spelling have actions without a public name.
        return allowed.contains(action) || NSStringFromSelector(action).contains("Spelling")
    }
}
