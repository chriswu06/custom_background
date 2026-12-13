import Testing
@testable import UnderlayCore

@Suite struct SpotifyArtworkColorTests {
    private typealias RGB = ArtworkColor

    @Test func whiteTextStaysReadableOnAnyArtwork() {
        for pixel in [RGB(1, 1, 1), RGB(1, 1, 0), RGB(0, 1, 1), RGB(1, 0, 0), RGB(0, 0, 0)] {
            let background = ArtworkColor.background(for: Array(repeating: pixel, count: 16))
            #expect(background.contrastWithWhite >= 7)
        }
    }

    @Test func prefersTheColorfulPartOfTheArtwork() {
        let pixels = Array(repeating: RGB(0.5, 0.5, 0.5), count: 60) + Array(repeating: RGB(0.8, 0.1, 0.1), count: 40)
        let background = ArtworkColor.background(for: pixels)
        #expect(background.red > background.green * 2)
    }

    @Test func withoutColorItIsSpotifysOwn() {
        #expect(ArtworkColor.background(for: []) == .spotifyBlack)
        #expect(ArtworkColor.background(for: Array(repeating: RGB(0.6, 0.6, 0.6), count: 9)) == .spotifyBlack)
    }
}
