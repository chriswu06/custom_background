import Foundation
import Testing
@testable import UnderlayCore

@Suite struct ClaudeMarkdownTests {
    @Test func blocks() {
        let text = """
        # Title

        First line
        second line

        - one
          - inner
        2. two
        > said

        ---
        ```swift
        let a = 1

        # not a heading
        ```
        After
        """
        #expect(MarkdownBlock.parse(text) == [
            .heading(level: 1, "Title"),
            .paragraph("First line\nsecond line"),
            .item(depth: 0, marker: "•", "one"),
            .item(depth: 1, marker: "•", "inner"),
            .item(depth: 0, marker: "2.", "two"),
            .quote("said"),
            .code(language: "swift", "let a = 1\n\n# not a heading"),
            .paragraph("After"),
        ])
    }

    /// While an answer streams in, its last code block has no end yet.
    @Test func anOpenCodeBlockIsAlreadyCode() {
        #expect(MarkdownBlock.parse("```\na") == [.code(language: "", "a")])
        #expect(MarkdownBlock.parse("```py") == [.code(language: "py", "")])
    }

    @Test func codeInsideAListKeepsItsOwnIndentOnly() {
        #expect(MarkdownBlock.parse("1. Run:\n   ```sh\n   a\n     b\n   ```\n2. Done") == [
            .item(depth: 0, marker: "1.", "Run:"), .code(language: "sh", "a\n  b"), .item(depth: 0, marker: "2.", "Done")])
    }

    @Test func aLongerFenceCanHoldAShorterOne() {
        #expect(MarkdownBlock.parse("````\n```\nx\n```\n````") == [.code(language: "", "```\nx\n```")])
    }

    @Test func textThatOnlyLooksLikeMarkup() {
        #expect(MarkdownBlock.parse("#hash\n-5 degrees\n1.5 liters\n**bold** start") == [
            .paragraph("#hash\n-5 degrees\n1.5 liters\n**bold** start")])
        #expect(MarkdownBlock.parse(" \n\n") == [])
    }

    @Test func linesAfterAnItemBelongToIt() {
        #expect(MarkdownBlock.parse("- one\n  more\n\n  still\n\nout") == [
            .item(depth: 0, marker: "•", "one\nmore"), .item(depth: 0, marker: "", "still"), .paragraph("out")])
    }

    @Test func inlineStyles() {
        #expect(InlineRun.parse("a **b** *c* `d` ~~e~~") == [
            .init("a "), .init("b", [.bold]), .init(" "), .init("c", [.italic]), .init(" "), .init("d", [.code]), .init(" "),
            .init("e", [.struck])])
        #expect(InlineRun.parse("one\ntwo") == [.init("one\ntwo")])
        #expect(InlineRun.parse("unfinished **bold") == [.init("unfinished **bold")])
    }

    @Test func onlyWebLinksAreLinks() {
        let url = URL(string: "https://example.com/a")!
        #expect(InlineRun.parse("[x](https://example.com/a)") == [.init("x", link: url)])
        #expect(InlineRun.parse("[x](file:///etc/passwd)") == [.init("x")])
        #expect(InlineRun.parse("[x](javascript:alert)") == [.init("x")])
        #expect(InlineRun.parse("[x](/relative)") == [.init("x")])
    }

    @Test func bareAddressesAreLinksButNotInCode() {
        let url = URL(string: "https://example.com/a")!
        #expect(InlineRun.parse("See https://example.com/a.") == [.init("See "), .init("https://example.com/a", link: url), .init(".")])
        #expect(InlineRun.parse("`https://example.com/a`") == [.init("https://example.com/a", [.code])])
    }
}
