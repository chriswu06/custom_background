import Foundation
import Testing
@testable import UnderlayCore

@Suite struct JournalMarkdownTests {
    /// Each style with the text it covers.
    private func found(_ line: String) -> [String] {
        journalStyles(in: line).map { style in
            let text = (line as NSString).substring(with: style.range)
            return switch style.kind {
            case .heading(let level): "h\(level):\(text)"
            case .bold: "b:\(text)"
            case .italic: "i:\(text)"
            case .mark: "m:\(text)"
            case .listMarker: "l:\(text)"
            }
        }
    }

    @Test func headings() {
        #expect(found("# Today") == ["h1:# Today", "m:# "])
        #expect(found("### A **b**") == ["h3:### A **b**", "m:### ", "b:b", "m:**", "m:**"])
        #expect(found("#tag") == [])
        #expect(found("####### seven") == [])
        #expect(found("a # b") == [])
    }

    @Test func boldAndItalic() {
        #expect(found("a **bold** and *it*") == ["b:bold", "m:**", "m:**", "i:it", "m:*", "m:*"])
        #expect(found("__bold__ _it_") == ["b:bold", "m:__", "m:__", "i:it", "m:_", "m:_"])
        #expect(found("***both***") == ["b:both", "i:both", "m:***", "m:***"])
        #expect(found("**a *b* c**") == ["b:a *b* c", "m:**", "m:**", "i:b", "m:*", "m:*"])
        #expect(found("*a **b** c*") == ["b:b", "m:**", "m:**", "i:a **b** c", "m:*", "m:*"])
        #expect(found("👋🏽 *héllo*") == ["i:héllo", "m:*", "m:*"])
    }

    @Test(arguments: ["2 * 3 * 4", "snake_case_name", "a ** b **", "**open", "* ", "\\*no\\*", "****", "5*3*2"])
    func leavesOtherTextAlone(_ line: String) {
        #expect(found(line).filter { !$0.hasPrefix("l:") } == [])
    }

    @Test func lists() {
        #expect(found("- milk") == ["l:- "])
        #expect(found("  * *milk*") == ["l:  * ", "i:milk", "m:*", "m:*"])
        #expect(found("12. twelve") == ["l:12. "])
        #expect(found("+ a") == ["l:+ "])
        #expect(found("-5 degrees") == [])
        #expect(found("2026. ") == ["l:2026. "])
        #expect(found("---") == [])
    }

    /// Takes a fraction of a second unless every mark looks through the whole rest of the line.
    @Test(.timeLimit(.minutes(1))) func staysQuickOnALongLine() {
        _ = journalStyles(in: String(repeating: "*a **b _c ", count: 5_000))
    }
}
