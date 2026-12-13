import Foundation

/// Finds the text in an attributed string that was archived in Apple's old "typedstream" format, as Messages does.
/// Only the text is looked for: nothing in the archive is turned into objects, since it may come from anybody.
enum PackedText {
    /// Nil if there is none, or the format is another one.
    static func text(in data: Data) -> String? {
        // The string is the first object of its class: its name, then how the classes are numbered, then "+" for bytes.
        guard let name = data.range(of: Data("NSString".utf8)),
              let plus = data[name.upperBound...].prefix(16).firstIndex(of: 0x2B) else { return nil }
        var rest = data[(plus + 1)...]
        guard let count = length(&rest), count <= rest.count else { return nil }
        return String(data: rest.prefix(count), encoding: .utf8)
    }

    /// One byte, or a mark for two or four that follow, lowest first.
    private static func length(_ rest: inout Data.SubSequence) -> Int? {
        guard let first = rest.popFirst() else { return nil }
        let size = switch first {
        case 0x81: 2
        case 0x82: 4
        case 0x80, 0x83...: 0
        default: -1
        }
        if size < 0 { return Int(first) }
        guard size > 0, rest.count >= size else { return nil }
        let bytes = rest.prefix(size)
        rest = rest.dropFirst(size)
        return bytes.reversed().reduce(0) { $0 << 8 | Int($1) }
    }
}
