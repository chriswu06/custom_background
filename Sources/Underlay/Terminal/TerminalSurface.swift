import AppKit
import SwiftTerm
import UnderlayCore

/// The terminal with a margin around it, in the colors of light or dark.
final class TerminalSurface: NSView {
    let terminal: InputTerminalView

    private static let margin: CGFloat = 8

    init(preferences: TerminalPreferences) {
        var options = TerminalOptions.default
        options.scrollback = preferences.scrollback
        // A program could otherwise read back what another one printed.
        options.enableRectangularAreaChecksum = false
        // The usual 80 × 25 or so until there is a real size.
        let frame = CGRect(x: 0, y: 0, width: 700, height: 420)
        terminal = InputTerminalView(frame: frame.insetBy(dx: Self.margin, dy: Self.margin),
                                     font: Self.font(preferences.fontSize), options: options)
        super.init(frame: frame)
        wantsLayer = true
        terminal.autoresizingMask = [.width, .height]
        terminal.optionAsMetaKey = preferences.optionAsMeta
        // Programs choose colors for a background they don't know.
        terminal.minimumContrastRatio = 4.5
        terminal.setAccessibilityLabel("Terminal")
        addSubview(terminal)
        applyColors()
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    func apply(_ new: TerminalPreferences, replacing old: TerminalPreferences) {
        if new.fontSize != old.fontSize { terminal.font = Self.font(new.fontSize) }
        if new.scrollback != old.scrollback { terminal.changeScrollback(new.scrollback) }
        terminal.optionAsMetaKey = new.optionAsMeta
    }

    private static func font(_ size: Double) -> NSFont { .monospacedSystemFont(ofSize: size, weight: .regular) }

    // MARK: Colors

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        applyColors()
    }

    private func applyColors() {
        let isDark = effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
        let colors = isDark ? TerminalColors.dark : .light
        layer?.backgroundColor = colors.background.withAlphaComponent(TerminalColors.opacity).cgColor
        terminal.installColors(colors.palette)
        terminal.nativeForegroundColor = colors.text
        // Clear, because the surface draws it, margin included.
        terminal.nativeBackgroundColor = colors.background.withAlphaComponent(0)
        terminal.caretColor = colors.text
        terminal.selectedTextBackgroundColor = colors.selection
        terminal.selectedTextForegroundColor = colors.text
        // Programs that asked are told that light changed to dark.
        terminal.updateColorScheme(isDark ? .dark : .light)
    }

    // MARK: Input

    /// Every key with ⌘ or ⌃ comes past here first.
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if terminal.isFirstResponder {
            let modifiers = Shortcut.Modifiers(event.modifierFlags)
            if modifiers.contains(.control) { terminal.onInput() }
            // SwiftTerm switches Option and Meta with ⌥⌘O, which would contradict the setting.
            if modifiers == [.option, .command], event.charactersIgnoringModifiers?.lowercased() == "o" { return true }
        }
        return super.performKeyEquivalent(with: event)
    }

    /// The margin belongs to the terminal too.
    override func mouseDown(with event: NSEvent) { window?.makeFirstResponder(terminal) }
}

/// SwiftTerm's view, without what Underlay decides itself.
final class InputTerminalView: LocalProcessTerminalView {
    /// The user typed or pasted something. Return and the like alone don't count.
    var onInput: () -> Void = {}

    /// The program ended, with this exit code or by a signal, or could not be started.
    var onExit: (Int32?) -> Void = { _ in }

    var isFirstResponder: Bool { window?.firstResponder === self }

    override func insertText(_ string: Any, replacementRange: NSRange) {
        onInput()
        super.insertText(string, replacementRange: replacementRange)
    }

    /// Only web addresses open, so only they look like links.
    override func pointerShowsHand(overLink link: String, isExplicit: Bool) -> Bool { webLink(link) != nil }

    /// Never a file of this Mac, whatever the output says.
    override func resolveLocalLink(_ link: String, shellDirectory: URL?) -> TerminalLocalLinkResolution { .blocked }

    override func paste(_ sender: Any) {
        onInput()
        super.paste(sender)
    }

    override func processTerminated(_ source: LocalProcess, exitCode: Int32?) {
        super.processTerminated(source, exitCode: exitCode)
        onExit(exitCode)
    }

    override func processFailedToStart(_ source: LocalProcess, error: LocalProcessError) {
        super.processFailedToStart(source, error: error)
        onExit(nil)
    }
}
