import Testing
@testable import UnderlayCore

@Suite struct SpotifyLyricsTextTests {
    private func lines(_ text: String) -> [String] {
        TimedLyrics(lrc: text)?.lines.map { "\($0.start) \($0.text)" } ?? []
    }

    @Test func readsStampsWithAndWithoutFractions() {
        #expect(lines("[00:01.50] one\n[00:02] two\n[01:03.125]three\n[00:04:50] four")
            == ["1.5 one", "2.0 two", "4.5 four", "63.125 three"])
    }

    @Test func aLineWithSeveralStampsIsRepeated() {
        #expect(lines("[00:05.00][00:15.00] again\n[00:10.00] between") == ["5.0 again", "10.0 between", "15.0 again"])
    }

    @Test func aPositiveOffsetShowsLinesEarlier() {
        #expect(lines("[offset:+500]\n[00:02.00] a") == ["1.5 a"])
        #expect(lines("[00:02.00] a\n[offset: -250 ]") == ["2.25 a"])
        #expect(lines("[offset:5000]\n[00:02.00] a") == ["0.0 a"])
    }

    @Test func skipsMetadataAndTextWithoutAStamp() {
        #expect(lines("[ar:Nobody]\n[ti:Nothing]\n[length:03:20]\n# note\nno stamp\n[00:01.00] a") == ["1.0 a"])
    }

    @Test func emptyLinesArePausesAndAreNotDoubled() {
        #expect(lines("[00:01.00] a\r\n[00:02.00]\r\n[00:03.00]  \r\n[00:04.00] b")
            == ["1.0 a", "2.0 ", "4.0 b"])
    }

    @Test func keepsBracketsInTheTextAndDropsWordStamps() {
        #expect(lines("[00:01.00] [Choir] la\n[00:02.00] <00:02.10>one <00:02.50>two") == ["1.0 [Choir] la", "2.0 one two"])
    }

    @Test func withoutAnyTimedTextThereIsNothing() {
        #expect(TimedLyrics(lrc: "just text") == nil)
        #expect(TimedLyrics(lrc: "[00:01.00]\n[00:02.00] ") == nil)
        #expect(TimedLyrics(lrc: "") == nil)
    }

    @Test func findsTheLineBeingSung() throws {
        let lyrics = try #require(TimedLyrics(lrc: "[00:01.00] a\n[00:02.00] b\n[00:03.00] c"))
        #expect(lyrics.index(at: 0.9) == nil)
        #expect(lyrics.index(at: 1) == 0)
        #expect(lyrics.index(at: 2.99) == 1)
        #expect(lyrics.index(at: 900) == 2)
    }
}
