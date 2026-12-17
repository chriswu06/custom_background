import Foundation
import Testing
@testable import UnderlayCore

@Suite struct EmojiCatalogTests {
    private var all: [Emoji] { EmojiCatalog.groups.flatMap(\.emoji) }

    @Test func everyGroupOfAKeyboard() {
        #expect(EmojiCatalog.groups.map(\.id) == ["Smileys & Emotion", "People & Body", "Animals & Nature", "Food & Drink", "Travel & Places", "Activities",
                                                  "Objects", "Symbols", "Flags"])
        #expect(all.count > 1800)
        #expect(EmojiCatalog.groups.first?.emoji.first?.text == "😀")
        // Each once, and none of them only a skin tone.
        #expect(Set(all.map(\.text)).count == all.count)
        #expect(!all.contains { $0.name.contains("skin tone") })
    }

    @Test func skinTones() throws {
        let thumbs = try #require(all.first { $0.name == "thumbs up" })
        #expect(thumbs.tones == ["👍🏻", "👍🏼", "👍🏽", "👍🏾", "👍🏿"])
        #expect(thumbs.toned(0) == "👍" && thumbs.toned(3) == "👍🏽" && thumbs.toned(9) == "👍")
        let face = try #require(all.first { $0.name == "grinning face" })
        #expect(face.tones.isEmpty && face.toned(2) == "😀")
    }

    /// An emoji is typed into Messages as one key, which takes no more than 20 UTF-16 units.
    @Test func eachFitsInOneKey() {
        let long = all.flatMap { [$0.text] + $0.tones }.filter { $0.utf16.count > 20 }
        #expect(long.isEmpty, "\(long)")
    }

    @Test func searchesByName() {
        let thumbs = EmojiCatalog.search("thumbs").map(\.text)
        #expect(thumbs.contains("👍") && thumbs.contains("👎"))
        #expect(EmojiCatalog.search("Red HEART").map(\.text) == ["❤️"])
        #expect(EmojiCatalog.search("melt").map(\.text) == ["🫠"])
        // Words start the name's words.
        #expect(!EmojiCatalog.search("hum").contains { $0.text == "👍" })
        #expect(EmojiCatalog.search("   ").isEmpty && EmojiCatalog.search("zzqx").isEmpty)
        // Or the emoji itself, also in a tone.
        #expect(EmojiCatalog.search("👍🏽").map(\.text) == ["👍"])
    }

    @Test func theSameWithOrWithoutTheColorSign() {
        #expect(EmojiCatalog.same("❤️", "\u{2764}") && !EmojiCatalog.same("❤️", "🧡"))
        #expect(EmojiCatalog.find("\u{2764}")?.name == "red heart")
        #expect(EmojiCatalog.find("👍🏿")?.name == "thumbs up")
        #expect(EmojiCatalog.find("x") == nil)
    }

    @Test func readsItsData() {
        let groups = EmojiCatalog.parse("#One\n😀\tgrinning face\n👋\twaving hand\t1 2 3 4 5\n#Two\n🚗\tautomobile\t1 2\nbroken")
        #expect(groups.map(\.id) == ["One", "Two"])
        #expect(groups[0].emoji.map(\.tones.count) == [0, 5])
        // Not five tones: none.
        #expect(groups[1].emoji.map(\.tones) == [[]])
    }
}
