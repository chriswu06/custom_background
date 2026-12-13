import Foundation

enum MathToken: Equatable {
    case number(Double, text: String)
    case constant(Double)
    /// A variable, a parameter, or x. It may turn out not to be defined.
    case name(String)
    case function(MathFunction)
    /// One the user defined.
    case userFunction(String)
    /// The `_` after `log`; its base follows.
    case base
    case ans
    case plus, minus, times, divide, of, power
    case percent, factorial
    case open, close, bar, comma, root

    /// The sign in an error message.
    var sign: String {
        switch self {
        case .plus: "+"
        case .minus: "−"
        case .times: "×"
        case .divide: "÷"
        case .of: "of"
        case .power: "^"
        case .percent: "%"
        case .factorial: "!"
        case .root: "√"
        case .number(_, let text): text
        default: ""
        }
    }
}

/// The names the lines define.
struct MathNames: Equatable {
    var variables: Set<String> = []
    var functions: Set<String> = []

    func contains(_ name: String) -> Bool { variables.contains(name) || functions.contains(name) }

    /// Inside a function its parameter hides anything else of that name.
    func with(parameter: String) -> MathNames {
        MathNames(variables: variables.union([parameter]), functions: functions.subtracting([parameter]))
    }

    /// Words that can't be defined.
    static func isBuiltIn(_ word: String) -> Bool {
        let lower = word.count > 1 ? word.lowercased() : word
        return constants[lower] != nil || MathFunction.byName[lower] != nil || lower == "ans" || lower == "of"
    }

    static let constants: [String: Double] = ["e": M_E, "pi": .pi, "π": .pi]
}

struct MathTokenizer {
    private let names: MathNames
    private let text: [Character]
    private var index = 0
    private var depth = 0
    private var tokens: [MathToken] = []

    static func tokens(of text: String, names: MathNames) throws(MathError) -> [MathToken] {
        var tokenizer = MathTokenizer(names: names, text: Array(text))
        try tokenizer.run()
        return tokenizer.tokens
    }

    private init(names: MathNames, text: [Character]) {
        self.names = names
        self.text = text
    }

    private var current: Character? { index < text.count ? text[index] : nil }

    private func character(_ offset: Int) -> Character? {
        text.indices.contains(index + offset) ? text[index + offset] : nil
    }

    private static let signs: [Character: MathToken] = [
        "+": .plus, "-": .minus, "−": .minus, "–": .minus, "—": .minus, "*": .times, "×": .times, "·": .times, "⋅": .times, "∙": .times,
        "/": .divide, "÷": .divide, "∕": .divide, "⁄": .divide, "^": .power, "%": .percent, "!": .factorial, "|": .bar, "√": .root, ",": .comma,
        "(": .open, "[": .open, "{": .open, ")": .close, "]": .close, "}": .close, "π": .constant(.pi),
    ]

    private static let superscripts: [Character: Character] = [
        "⁰": "0", "¹": "1", "²": "2", "³": "3", "⁴": "4", "⁵": "5", "⁶": "6", "⁷": "7", "⁸": "8", "⁹": "9", "⁻": "-",
    ]

    private mutating func run() throws(MathError) {
        while let character = current {
            if character.isWhitespace {
                index += 1
            } else if character.isASCIIDigit || (character == "." && self.character(1)?.isASCIIDigit == true) {
                try number()
            } else if let token = Self.signs[character] {
                if token == .open { depth += 1 }
                if token == .close { depth -= 1 }
                tokens.append(token)
                index += 1
            } else if Self.superscripts[character] != nil {
                try superscript()
            } else if character.isNamePart {
                try word()
            } else {
                throw MathError("\(character) can't be used here.")
            }
        }
    }

    // MARK: Numbers

    private mutating func number() throws(MathError) {
        var digits = take { $0.isASCIIDigit || $0 == "." }
        // Outside brackets a comma between digits separates nothing.
        if depth <= 0, !digits.contains("."), current == ",", character(1)?.isASCIIDigit == true {
            let whole = digits
            var groups: [String] = []
            while current == ",", character(1)?.isASCIIDigit == true {
                index += 1
                groups.append(take { $0.isASCIIDigit })
            }
            let rest = current == "." ? take { $0.isASCIIDigit || $0 == "." } : ""
            let looksLikeThousands = groups.allSatisfy { $0.count == 3 } && whole.count <= 3 && !whole.hasPrefix("0")
            if groups.count == 1, rest.isEmpty {
                if looksLikeThousands {
                    throw MathError("Write \(whole + groups[0]) without the comma, or \(whole).\(groups[0]) with a point.")
                }
                digits = whole + "." + groups[0]
            } else {
                throw MathError(looksLikeThousands ? "Write \(whole + groups.joined() + rest) without the comma."
                    : "\(([whole] + groups).joined(separator: ",") + rest) is not a number.")
            }
        }
        if let exponent = exponent() { digits += exponent }
        guard let value = Double(digits) ?? Double(digits + "0") else { throw MathError("\(digits) is not a number.") }
        tokens.append(.number(value, text: digits))
    }

    /// `e3` or `e-3` right after the digits. Without digits behind it the e is the constant.
    private mutating func exponent() -> String? {
        guard current == "e" || current == "E" else { return nil }
        let hasSign = character(1) == "-" || character(1) == "+" || character(1) == "−"
        guard character(hasSign ? 2 : 1)?.isASCIIDigit == true else { return nil }
        let sign = hasSign && character(1) != "+" ? "-" : ""
        index += hasSign ? 2 : 1
        return "e" + sign + take { $0.isASCIIDigit }
    }

    private mutating func superscript() throws(MathError) {
        let text = String(take { Self.superscripts[$0] != nil }.compactMap { Self.superscripts[$0] })
        guard let value = Double(text) else { throw MathError("Something is missing after ^.") }
        tokens += value.sign == .minus ? [.power, .minus, .number(-value, text: text)] : [.power, .number(value, text: text)]
    }

    // MARK: Words

    /// A run of letters: one known name, or several written together as in `2axsinx`.
    private mutating func word() throws(MathError) {
        let run = take(while: \.isNamePart)
        if current == "_" {
            try wordWithSubscript(run)
        } else {
            try split(run)
        }
        // log2(8) and log10(8) are read as everywhere else; log2x is log(2x).
        if tokens.last == .function(.log) {
            for base in ["2", "10"] where String(text[index...].prefix(base.count + 1)) == base + "(" {
                tokens += [.base, .number(Double(base)!, text: base)]
                index += base.count
            }
        }
    }

    private mutating func wordWithSubscript(_ run: String) throws(MathError) {
        if run.lowercased().hasSuffix("log"), !names.contains(where: { $0.hasPrefix(run + "_") }) {
            index += 1
            if run.count > 3 { try split(String(run.dropLast(3))) }
            tokens += [.function(.log), .base]
            return
        }
        index += 1
        let label = current?.isASCIIDigit == true ? take(while: \.isASCIIDigit) : take { $0.isNamePart || $0.isASCIIDigit }
        guard !label.isEmpty else { throw MathError("Something is missing after _.") }
        let whole = run + "_" + label
        // The subscript belongs to the longest known name, else to the last letter: ax_1 is a · x_1.
        for start in run.indices where names.contains(String(run[start...]) + "_" + label) {
            if start > run.startIndex { try split(String(run[..<start])) }
            append(name: String(run[start...]) + "_" + label)
            return
        }
        let known = run.count > 1 ? (try? Self.split(String(run.dropLast()), names: names)) : []
        guard let known, known.allSatisfy(isDefined) else {
            throw MathError("\(whole) is not defined.")
        }
        tokens += known
        tokens.append(.name(String(run.suffix(1)) + "_" + label))
    }

    private mutating func split(_ run: String) throws(MathError) {
        let parts = try Self.split(run, names: names)
        let unknown = parts.contains { !isDefined($0) }
        // Nobody writes c · o · s · i · n · e, so a longer unknown run is a word.
        let isCall = text[index...].first { !$0.isWhitespace } == "("
        if unknown, run.count > (isCall ? 2 : 3) { throw MathError("\(run) is not defined.") }
        tokens += parts
    }

    private func isDefined(_ token: MathToken) -> Bool {
        if case .name(let name) = token { names.contains(name) || name == "x" || name == "y" } else { true }
    }

    private static func split(_ run: String, names: MathNames) throws(MathError) -> [MathToken] {
        var rest = run[...]
        var parts: [MathToken] = []
        while !rest.isEmpty {
            var length = rest.count
            while length > 0 {
                let word = String(rest.prefix(length))
                // "of" only stands alone, so that o · f can be written.
                if let token = token(for: word, names: names), token != .of || word.count == run.count {
                    parts.append(token)
                    break
                }
                length -= 1
            }
            if length == 0 {
                parts.append(.name(String(rest.prefix(1))))
                length = 1
            }
            rest = rest.dropFirst(length)
        }
        return parts
    }

    private static func token(for word: String, names: MathNames) -> MathToken? {
        if names.functions.contains(word) { return .userFunction(word) }
        if names.variables.contains(word) { return .name(word) }
        let lower = word.count > 1 ? word.lowercased() : word
        if let value = MathNames.constants[lower] { return .constant(value) }
        if let function = MathFunction.byName[lower] { return .function(function) }
        return lower == "ans" ? .ans : lower == "of" ? .of : nil
    }

    private mutating func append(name: String) {
        tokens.append(names.functions.contains(name) ? .userFunction(name) : .name(name))
    }

    private mutating func take(while matches: (Character) -> Bool) -> String {
        let start = index
        while let character = current, matches(character) { index += 1 }
        return String(text[start..<index])
    }
}

extension MathNames {
    func contains(where matches: (String) -> Bool) -> Bool {
        variables.contains(where: matches) || functions.contains(where: matches)
    }
}

extension Character {
    var isASCIIDigit: Bool { isASCII && isNumber }
    /// π is a sign of its own, so that 2πr works.
    var isNamePart: Bool { isLetter && self != "π" }
}
