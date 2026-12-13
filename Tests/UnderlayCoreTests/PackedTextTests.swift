import Foundation
import Testing
@testable import UnderlayCore

/// The archive Messages keeps a text in, made by the same part of macOS.
func packed(_ text: String, mutable: Bool = true) -> Data {
    let value = mutable ? NSMutableAttributedString(string: text) : NSAttributedString(string: text)
    if mutable, let value = value as? NSMutableAttributedString, !text.isEmpty {
        value.addAttribute(.init("__kIMMessagePartAttributeName"), value: 0, range: NSRange(location: 0, length: value.length))
    }
    // Deprecated, but the only way to write this format.
    let archiver = NSClassFromString("NSArchiver") as! NSObject.Type
    return archiver.perform(NSSelectorFromString("archivedDataWithRootObject:"), with: value).takeUnretainedValue() as! Data
}

@Suite struct PackedTextTests {
    @Test(arguments: ["Hi", "a", "Grüße aus Köln 🌧️👩‍👩‍👧", "line\nline", "\u{FFFC}\u{FFFC}with pictures", "NSString + NSString", "日本語のテキスト"])
    func texts(text: String) {
        #expect(PackedText.text(in: packed(text)) == text)
        #expect(PackedText.text(in: packed(text, mutable: false)) == text)
    }

    /// The length is written in one, three or five bytes.
    @Test(arguments: [126, 127, 128, 129, 130, 255, 256, 257, 32767, 32768, 65535, 65536, 70000])
    func lengths(count: Int) {
        let text = String(repeating: "x", count: count - 1) + "y"
        #expect(PackedText.text(in: packed(text)) == text)
    }

    @Test func emptyAndBroken() {
        #expect(PackedText.text(in: Data()) == nil)
        #expect(PackedText.text(in: Data("streamtyped NSString".utf8)) == nil)
        let whole = packed("A longer text to cut off")
        for end in 0..<whole.count { _ = PackedText.text(in: whole.prefix(end)) }
        #expect(PackedText.text(in: whole.prefix(whole.count / 3)) == nil)
        #expect(PackedText.text(in: packed("")) ?? "" == "")
    }

    @Test func noiseNeverCrashes() {
        var noise = Data("NSString".utf8)
        for _ in 0..<2000 {
            noise = Data("\u{4}\u{b}streamtyped".utf8) + Data("NSString".utf8) + Data((0..<40).map { _ in UInt8.random(in: 0...255) })
            _ = PackedText.text(in: noise)
        }
    }

    @Test func aSliceWorksToo() {
        let data = Data([9, 9, 9]) + packed("Hello")
        #expect(PackedText.text(in: data.dropFirst(3)) == "Hello")
    }
}
