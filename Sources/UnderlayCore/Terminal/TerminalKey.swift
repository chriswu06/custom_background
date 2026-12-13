/// The keys the Terminal panel keeps for itself. All others go to the program in the terminal.
public enum TerminalKey: Equatable, Sendable {
    case newTab, closeTab, previousTab, nextTab
    /// Counted from 1.
    case tab(Int)
    case clear, biggerText, smallerText, standardText

    /// `characters` is what the key types without ⌘.
    public init?(characters: String, modifiers: Shortcut.Modifiers) {
        guard modifiers.contains(.command), modifiers.isSubset(of: [.command, .shift]) else { return nil }
        let hasShift = modifiers.contains(.shift)
        switch characters {
        case "+", "=": self = .biggerText
        case "-": self = .smallerText
        case "0": self = .standardText
        case "1", "2", "3", "4", "5", "6", "7", "8", "9": self = .tab(Int(characters) ?? 1)
        case "[" where hasShift, "{" where hasShift: self = .previousTab
        case "]" where hasShift, "}" where hasShift: self = .nextTab
        case "t" where !hasShift: self = .newTab
        case "w" where !hasShift: self = .closeTab
        case "k" where !hasShift: self = .clear
        default: return nil
        }
    }
}

/// What ending these programs would interrupt, one for each tab that is not just waiting for a command.
public func terminalWork(running programs: [String]) -> String? {
    switch programs.count {
    case 0: nil
    case 1: "“\(programs[0])” is still running in a terminal tab."
    default: "\(programs.count) terminal tabs are still running."
    }
}
