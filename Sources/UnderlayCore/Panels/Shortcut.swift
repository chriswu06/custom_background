/// A key with its modifiers. Two shortcuts are equal if the same keys press them.
public struct Shortcut: Codable, Equatable, Sendable {
    public struct Modifiers: OptionSet, Codable, Hashable, Sendable {
        public let rawValue: Int
        public init(rawValue: Int) { self.rawValue = rawValue }

        public static let control = Modifiers(rawValue: 1)
        public static let option = Modifiers(rawValue: 2)
        public static let shift = Modifiers(rawValue: 4)
        public static let command = Modifiers(rawValue: 8)
    }

    /// The virtual key code, which does not depend on the keyboard layout.
    public let keyCode: UInt16
    public let modifiers: Modifiers
    /// What was on the key when it was recorded.
    public let keyLabel: String

    public init(keyCode: UInt16, modifiers: Modifiers, keyLabel: String) {
        self.keyCode = keyCode
        self.modifiers = modifiers
        self.keyLabel = keyLabel
    }

    public static func == (a: Shortcut, b: Shortcut) -> Bool {
        a.keyCode == b.keyCode && a.modifiers == b.modifiers
    }

    /// As in a menu, such as "⌥⌘K".
    public var title: String {
        let symbols: [(Modifiers, String)] = [(.control, "⌃"), (.option, "⌥"), (.shift, "⇧"), (.command, "⌘")]
        return symbols.filter { modifiers.contains($0.0) }.map(\.1).joined() + keyLabel
    }

    /// What to call a key that types `characters` without modifiers.
    public static func label(keyCode: UInt16, characters: String) -> String {
        if let name = keyNames[keyCode] { return name }
        return characters.isEmpty ? "Key \(keyCode)" : characters.uppercased()
    }

    private static let keyNames: [UInt16: String] = [
        36: "↩", 48: "⇥", 49: "Space", 51: "⌫", 53: "⎋", 76: "⌤", 117: "⌦",
        115: "↖", 119: "↘", 116: "⇞", 121: "⇟", 123: "←", 124: "→", 125: "↓", 126: "↑",
        122: "F1", 120: "F2", 99: "F3", 118: "F4", 96: "F5", 97: "F6",
        98: "F7", 100: "F8", 101: "F9", 109: "F10", 103: "F11", 111: "F12",
    ]
}

public struct PanelShortcuts: Codable, Equatable, Sendable {
    public enum Role: String, CaseIterable, Codable, Identifiable, Sendable {
        case cycle, previous, next, previousAlways, nextAlways, wheel, palette, capture, slide, half

        /// These work in every app.
        public static let global: [Role] = [.cycle, .wheel, .palette, .capture, .slide, .half]

        public var id: Self { self }

        public var title: String {
            switch self {
            case .cycle: "Change mode"
            case .previous: "Previous panel"
            case .next: "Next panel"
            case .previousAlways: "Previous panel, even while typing"
            case .nextAlways: "Next panel, even while typing"
            case .wheel: "Tab wheel"
            case .palette: "Search tabs"
            case .capture: "Quick capture"
            case .slide: "Slide-out panel"
            case .half: "Front: whole or half screen"
            }
        }

        /// These work while something is being typed in.
        var needsModifier: Bool { self != .previous && self != .next }
    }

    private var cycle, previous, next, previousAlways, nextAlways, wheel, palette, capture, slide, half: Shortcut

    public static let standard = PanelShortcuts(
        cycle: Shortcut(keyCode: 40, modifiers: [.option, .command], keyLabel: "K"),
        previous: Shortcut(keyCode: 123, modifiers: [], keyLabel: "←"),
        next: Shortcut(keyCode: 124, modifiers: [], keyLabel: "→"),
        previousAlways: Shortcut(keyCode: 123, modifiers: [.control, .option], keyLabel: "←"),
        nextAlways: Shortcut(keyCode: 124, modifiers: [.control, .option], keyLabel: "→"),
        wheel: Shortcut(keyCode: 48, modifiers: .option, keyLabel: "⇥"),
        palette: Shortcut(keyCode: 48, modifiers: [.option, .shift], keyLabel: "⇥"),
        capture: Shortcut(keyCode: 45, modifiers: [.control, .option], keyLabel: "N"),
        // Not one of VS Code's own (checked 2026-12-15 against VS Code 1.150 and its extensions).
        slide: Shortcut(keyCode: 32, modifiers: [.option, .command], keyLabel: "U"),
        // ⌥⌘L, the first idea, is Downloads in Finder and Safari, and VS Code has a use for it. ⌥⌘\ is none of macOS's, VS Code's
        // (1.150 and its extensions) or Underlay's (checked 2026-12-15), and the backslash looks like the line between two halves.
        half: Shortcut(keyCode: 42, modifiers: [.option, .command], keyLabel: "\\"))

    public subscript(role: Role) -> Shortcut {
        get { self[keyPath: Self.path(role)] }
        set { self[keyPath: Self.path(role)] = newValue }
    }

    private static func path(_ role: Role) -> WritableKeyPath<PanelShortcuts, Shortcut> {
        switch role {
        case .cycle: \.cycle
        case .previous: \.previous
        case .next: \.next
        case .previousAlways: \.previousAlways
        case .nextAlways: \.nextAlways
        case .wheel: \.wheel
        case .palette: \.palette
        case .capture: \.capture
        case .slide: \.slide
        case .half: \.half
        }
    }

    /// Why `shortcut` can't be used for `role`, or nil if it can.
    public func problem(setting role: Role, to shortcut: Shortcut) -> String? {
        if shortcut.modifiers.isEmpty, Key.all.contains(shortcut.keyCode) {
            return "Return and Esc already have a use in Underlay."
        }
        if role.needsModifier, shortcut.modifiers.isDisjoint(with: [.command, .option, .control]) {
            return "Add ⌘, ⌥ or ⌃. Without one, typing would trigger it."
        }
        if shortcut.modifiers == .command, "ACQSVWXZ".contains(shortcut.keyLabel.uppercased()) {
            return "\(shortcut.title) is a standard shortcut for editing."
        }
        if let other = Role.allCases.first(where: { $0 != role && self[$0] == shortcut }) {
            return "Already used for “\(other.title)”."
        }
        return nil
    }
}

extension PanelShortcuts {
    /// Shortcuts that came with an update are not in what was saved before it. They get their standard keys, with ⌃ added
    /// if the user already chose those for something else.
    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        self = .standard
        cycle = try values.decode(Shortcut.self, forKey: .cycle)
        previous = try values.decode(Shortcut.self, forKey: .previous)
        next = try values.decode(Shortcut.self, forKey: .next)
        previousAlways = try values.decode(Shortcut.self, forKey: .previousAlways)
        nextAlways = try values.decode(Shortcut.self, forKey: .nextAlways)
        for (role, key) in [(Role.wheel, CodingKeys.wheel), (.palette, .palette), (.capture, .capture), (.slide, .slide), (.half, .half)] {
            if let saved = try values.decodeIfPresent(Shortcut.self, forKey: key) {
                self[role] = saved
            } else if Role.allCases.contains(where: { $0 != role && self[$0] == self[role] }) {
                self[role] = Shortcut(keyCode: self[role].keyCode, modifiers: self[role].modifiers.union(.control), keyLabel: self[role].keyLabel)
            }
        }
    }
}

private enum Key {
    static let `return`: UInt16 = 36
    static let enter: UInt16 = 76
    static let escape: UInt16 = 53
    static let all: Set<UInt16> = [`return`, enter, escape]
}

public enum PanelKeyAction: Equatable, Sendable {
    /// Go this many panels forward.
    case switchBy(Int)
    /// Start typing in the panel.
    case focus
    /// Let the panel have the key.
    case none
}

/// What a key press in Front does.
public func panelKeyAction(keyCode: UInt16, modifiers: Shortcut.Modifiers, isTyping: Bool,
                           shortcuts: PanelShortcuts) -> PanelKeyAction {
    let pressed = Shortcut(keyCode: keyCode, modifiers: modifiers, keyLabel: "")
    if pressed == shortcuts[.previousAlways] { return .switchBy(-1) }
    if pressed == shortcuts[.nextAlways] { return .switchBy(1) }
    guard !isTyping else { return .none }
    if pressed == shortcuts[.previous] { return .switchBy(-1) }
    if pressed == shortcuts[.next] { return .switchBy(1) }
    return modifiers.isEmpty && (keyCode == Key.return || keyCode == Key.enter) ? .focus : .none
}

/// Whether a key pressed while nothing has the keyboard is the beginning of a text.
public func startsTyping(_ characters: String?, modifiers: Shortcut.Modifiers) -> Bool {
    guard modifiers.isDisjoint(with: [.command, .control]), let characters, characters.count == 1,
          let scalar = characters.unicodeScalars.first else { return false }
    // Arrow and function keys have characters from the private range.
    return switch scalar.properties.generalCategory {
    case .control, .privateUse, .spaceSeparator, .lineSeparator, .paragraphSeparator, .unassigned: false
    default: true
    }
}
