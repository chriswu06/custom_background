import Foundation

/// JSON that comes back as it was read: the order of fields, repeated ones, and how each number and
/// string is written. `JSONSerialization` keeps none of these, and other tools' fields must survive.
enum RawJSON: Equatable, Sendable {
    struct Member: Equatable, Sendable {
        /// With its quotes, as in the file.
        var name: String
        var value: RawJSON
    }

    case object([Member])
    case array([RawJSON])
    /// A string, number, `true`, `false` or `null`, exactly as in the file.
    case token(String)

    struct SyntaxError: Error, Equatable {
        let line: Int
    }

    init(_ string: String) { self = .token(Self.quoted(string)) }
    init(_ number: Int) { self = .token(String(number)) }

    init(parsing data: Data) throws(SyntaxError) {
        var parser = Parser(bytes: Array(data))
        self = try parser.parse()
    }

    // MARK: Values

    var string: String? {
        guard case .token(let token) = self, token.hasPrefix("\"") else { return nil }
        return Self.unquoted(token)
    }

    /// A number without a fraction, however it is written.
    var integer: Int? {
        guard case .token(let token) = self, let first = token.utf8.first, first == 0x2D || (0x30...0x39).contains(first)
        else { return nil }
        return Int(token) ?? Double(token).flatMap(Int.init(exactly:))
    }

    var members: [Member]? {
        if case .object(let members) = self { members } else { nil }
    }

    var elements: [RawJSON]? {
        if case .array(let elements) = self { elements } else { nil }
    }

    /// A field of an object. Of repeated ones the last counts, as in most JSON readers.
    /// Setting keeps its place; a new one goes to the end.
    subscript(name: String) -> RawJSON? {
        get { members?.last { Self.unquoted($0.name) == name }?.value }
        set {
            guard var members, let newValue else { return }
            if let index = members.lastIndex(where: { Self.unquoted($0.name) == name }) {
                members[index].value = newValue
            } else {
                members.append(Member(name: Self.quoted(name), value: newValue))
            }
            self = .object(members)
        }
    }

    /// Takes a field out, also if it is there more than once.
    mutating func remove(_ name: String) {
        guard let members else { return }
        self = .object(members.filter { Self.unquoted($0.name) != name })
    }

    // MARK: Writing

    /// Indented by two spaces.
    var text: String {
        var out = ""
        write(to: &out, indent: "")
        return out
    }

    private func write(to out: inout String, indent: String) {
        let inner = indent + "  "
        switch self {
        case .token(let token): out += token
        case .array(let elements) where elements.isEmpty: out += "[]"
        case .object(let members) where members.isEmpty: out += "{}"
        case .array(let elements):
            out += "["
            for (index, element) in elements.enumerated() {
                out += (index == 0 ? "\n" : ",\n") + inner
                element.write(to: &out, indent: inner)
            }
            out += "\n" + indent + "]"
        case .object(let members):
            out += "{"
            for (index, member) in members.enumerated() {
                out += (index == 0 ? "\n" : ",\n") + inner + member.name + ": "
                member.value.write(to: &out, indent: inner)
            }
            out += "\n" + indent + "}"
        }
    }

    private static func quoted(_ string: String) -> String {
        var out = "\""
        for scalar in string.unicodeScalars {
            switch scalar {
            case "\"": out += "\\\""
            case "\\": out += "\\\\"
            case "\n": out += "\\n"
            case "\r": out += "\\r"
            case "\t": out += "\\t"
            case _ where scalar.value < 0x20: out += String(format: "\\u%04x", scalar.value)
            default: out.unicodeScalars.append(scalar)
            }
        }
        return out + "\""
    }

    /// `token` has been checked by the parser. Half of a surrogate pair becomes "\u{FFFD}".
    private static func unquoted(_ token: String) -> String {
        guard token.utf8.contains(0x5C) else { return String(token.dropFirst().dropLast()) }
        var units: [UInt16] = []
        var rest = Array(token.utf16.dropFirst().dropLast())[...]
        while let unit = rest.popFirst() {
            guard unit == 0x5C, let escape = rest.popFirst() else { units.append(unit); continue }
            switch UnicodeScalar(escape) {
            case "n": units.append(0x0A)
            case "r": units.append(0x0D)
            case "t": units.append(0x09)
            case "b": units.append(0x08)
            case "f": units.append(0x0C)
            case "u":
                units.append(UInt16(String(decoding: rest.prefix(4), as: UTF16.self), radix: 16) ?? 0xFFFD)
                rest = rest.dropFirst(4)
            default: units.append(escape)
            }
        }
        return String(decoding: units, as: UTF16.self)
    }
}

private struct Parser {
    let bytes: [UInt8]
    var position = 0

    /// Deeper nesting is refused, so that a made-up file can't use up the stack.
    private static let maxDepth = 200

    mutating func parse() throws(RawJSON.SyntaxError) -> RawJSON {
        guard String(decoding: bytes, as: UTF8.self).utf8.elementsEqual(bytes) else { throw RawJSON.SyntaxError(line: 1) }
        if bytes.starts(with: [0xEF, 0xBB, 0xBF]) { position = 3 }
        let value = try value(depth: 0)
        skipSpace()
        guard position == bytes.count else { throw error }
        return value
    }

    private var current: UInt8? { position < bytes.count ? bytes[position] : nil }

    private var error: RawJSON.SyntaxError {
        RawJSON.SyntaxError(line: 1 + bytes[..<position].count { $0 == 0x0A })
    }

    private mutating func skipSpace() {
        while let byte = current, [0x20, 0x09, 0x0A, 0x0D].contains(byte) { position += 1 }
    }

    /// Takes `byte` if it is next.
    private mutating func take(_ byte: Character) -> Bool {
        guard current == byte.asciiValue else { return false }
        position += 1
        return true
    }

    private mutating func value(depth: Int) throws(RawJSON.SyntaxError) -> RawJSON {
        guard depth < Self.maxDepth else { throw error }
        skipSpace()
        if take("{") {
            var members: [RawJSON.Member] = []
            skipSpace()
            if take("}") { return .object([]) }
            repeat {
                skipSpace()
                let name = try string()
                skipSpace()
                guard take(":") else { throw error }
                members.append(.init(name: name, value: try value(depth: depth + 1)))
                skipSpace()
            } while take(",")
            guard take("}") else { throw error }
            return .object(members)
        }
        if take("[") {
            var elements: [RawJSON] = []
            skipSpace()
            if take("]") { return .array([]) }
            repeat {
                elements.append(try value(depth: depth + 1))
                skipSpace()
            } while take(",")
            guard take("]") else { throw error }
            return .array(elements)
        }
        if current == 0x22 { return .token(try string()) }
        for word in ["true", "false", "null"] where bytes[position...].starts(with: word.utf8) {
            position += word.utf8.count
            return .token(word)
        }
        return .token(try number())
    }

    private mutating func string() throws(RawJSON.SyntaxError) -> String {
        let start = position
        guard take("\"") else { throw error }
        while let byte = current, byte != 0x22 {
            guard byte >= 0x20 else { throw error }
            position += 1
            guard byte == 0x5C else { continue }
            guard let escape = current else { throw error }
            position += 1
            if escape == 0x75 {
                let digits = bytes[position...].prefix(4)
                guard digits.count == 4, digits.allSatisfy({ UnicodeScalar($0).properties.isASCIIHexDigit }) else { throw error }
                position += 4
            } else if !#""\/bfnrt"#.utf8.contains(escape) {
                throw error
            }
        }
        guard take("\"") else { throw error }
        return token(from: start)
    }

    private mutating func number() throws(RawJSON.SyntaxError) -> String {
        let start = position
        _ = take("-")
        if !take("0") { try digits() }
        if take(".") { try digits() }
        if take("e") || take("E") {
            _ = take("+") || take("-")
            try digits()
        }
        return token(from: start)
    }

    private mutating func digits() throws(RawJSON.SyntaxError) {
        let start = position
        while let byte = current, (0x30...0x39).contains(byte) { position += 1 }
        guard position > start else { throw error }
    }

    private func token(from start: Int) -> String { String(decoding: bytes[start..<position], as: UTF8.self) }
}
