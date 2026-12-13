import Foundation
import Testing
@testable import UnderlayCore

@Suite struct NotesRawJSONTests {
    private func roundTrip(_ text: String) throws -> String { try RawJSON(parsing: Data(text.utf8)).text }

    @Test func layoutIsTwoSpaces() throws {
        #expect(try roundTrip(#"{"a":[1,{"b":null}],"c":[],"d":{}}"#) == """
        {
          "a": [
            1,
            {
              "b": null
            }
          ],
          "c": [],
          "d": {}
        }
        """)
    }

    @Test(arguments: ["1.0", "1e3", "-0", "0.1", "12345678901234567890123", "1E+2", #""\u00e9\/\ud83d\ude00""#,
                      #""\ud800""#, "true", "false", "null", #""""#, #""é 😀""#])
    func valuesComeBackExactly(token: String) throws {
        #expect(try roundTrip("[\(token)]") == "[\n  \(token)\n]")
    }

    @Test func orderAndRepeatedNamesStay() throws {
        #expect(try roundTrip(#"{"z":1,"a":2,"z":3}"#) == "{\n  \"z\": 1,\n  \"a\": 2,\n  \"z\": 3\n}")
    }

    @Test(arguments: ["", " ", "{", "[1,]", "{\"a\":1,}", "{a:1}", "01", "1.", ".5", "+1", "1e", "nul", "[1] x", "\"a",
                      "\"\\x\"", "\"\\u12g4\"", "\"a\nb\"", "'a'", "[1 2]", "{\"a\" 1}", "// x\n{}", "NaN"])
    func whatIsNotJSONIsRefused(text: String) {
        #expect(throws: RawJSON.SyntaxError.self) { try RawJSON(parsing: Data(text.utf8)) }
    }

    @Test func brokenUTF8AndEndlessNestingAreRefused() {
        #expect(throws: RawJSON.SyntaxError.self) { try RawJSON(parsing: Data([0x22, 0xFF, 0x22])) }
        #expect(throws: RawJSON.SyntaxError.self) {
            try RawJSON(parsing: Data(String(repeating: "[", count: 1_000_000).utf8))
        }
    }

    @Test func errorsNameTheLine() {
        #expect(throws: RawJSON.SyntaxError(line: 3)) { try RawJSON(parsing: Data("{\n\"a\": 1,\n}".utf8)) }
    }

    @Test func stringsAreDecodedAndWritten() throws {
        let text = "a \"b\" \\ \n\t\r\u{1} / é 😀"
        #expect(RawJSON(text).string == text)
        #expect(try RawJSON(parsing: Data(RawJSON(text).text.utf8)).string == text)
        #expect(RawJSON("a/b\n\u{1}").text == #""a/b\n\u0001""#)
        #expect(try RawJSON(parsing: Data(#""\u00e9\ud83d\ude00\ud800x\/""#.utf8)).string == "é😀\u{FFFD}x/")
        #expect(RawJSON(5).string == nil)
    }

    @Test func wholeNumbers() throws {
        func integer(_ token: String) throws -> Int? { try RawJSON(parsing: Data(token.utf8)).integer }
        #expect(try integer("42") == 42)
        #expect(try integer("1.0") == 1)
        #expect(try integer("1.5") == nil)
        #expect(try integer("1e400") == nil)
        #expect(try integer(#""1""#) == nil)
    }
}
