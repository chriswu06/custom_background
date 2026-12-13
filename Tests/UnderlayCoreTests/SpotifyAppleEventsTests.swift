import Foundation
import Testing
@testable import UnderlayCore

/// Answers events as the Spotify app does, and writes down what was asked. Nothing leaves this process.
private final class FakeSpotifyApp {
    var values: [String: NSAppleEventDescriptor] = [
        "pPlS": .init(enumCode: code("kPSP")), "pPos": .init(double: 12.5), "pVol": .init(int32: 60),
        "pShu": .init(boolean: true), "pRep": .init(boolean: false),
        "pTrk/ID  ": .init(string: "spotify:track:t1"), "pTrk/pnam": .init(string: "One"), "pTrk/pArt": .init(string: "Ann"),
        "pTrk/pAlb": .init(string: "Disc"), "pTrk/pDur": .init(int32: 61500), "pTrk/aUrl": .init(string: "https://i.scdn.co/a"),
    ]
    var log: [String] = []
    var refusal: Int?

    func send(_ event: NSAppleEventDescriptor) throws -> NSAppleEventDescriptor {
        if let refusal { throw NSError(domain: NSOSStatusErrorDomain, code: refusal) }
        let direct = event.paramDescriptor(forKeyword: code("----"))
        let reply = NSAppleEventDescriptor.record()
        switch text(event.eventClass) + text(event.eventID) {
        case "coregetd":
            let path = path(direct)
            log.append("get \(path)")
            if let value = values[path] {
                reply.setDescriptor(value, forKeyword: code("----"))
            } else {
                reply.setDescriptor(.init(int32: -1728), forKeyword: code("errn"))
            }
        case "coresetd":
            log.append("set \(path(direct)) \(event.paramDescriptor(forKeyword: code("data"))?.stringValue ?? "-")")
        case let command:
            let context = event.paramDescriptor(forKeyword: code("cotx"))?.stringValue
            log.append(([command, direct?.stringValue, context] as [String?]).compactMap { $0 }.joined(separator: " "))
        }
        return reply
    }

    /// "pTrk/pnam" for the name of the current track.
    private func path(_ specifier: NSAppleEventDescriptor?) -> String {
        guard let specifier, specifier.descriptorType == code("obj ") else { return "" }
        let container = path(specifier.forKeyword(code("from")))
        let property = specifier.forKeyword(code("seld")).map { text($0.typeCodeValue) } ?? "?"
        return container.isEmpty ? property : "\(container)/\(property)"
    }
}

private func code(_ text: String) -> FourCharCode { text.utf8.reduce(0) { $0 << 8 | FourCharCode($1) } }
private func text(_ code: FourCharCode) -> String {
    String(decoding: [24, 16, 8, 0].map { UInt8(truncatingIfNeeded: code >> $0) }, as: UTF8.self)
}

@Suite struct SpotifyAppleEventsTests {
    private let app = FakeSpotifyApp()
    private var events: SpotifyAppleEvents { SpotifyAppleEvents(target: .currentProcess(), now: Date(timeIntervalSince1970: 9), send: app.send) }

    @Test func readsWhatIsPlaying() throws {
        let playback = try #require(try events.playback(known: nil))
        #expect(playback == SpotifyPlayback(
            item: SpotifyItem(kind: .track, id: "t1", uri: "spotify:track:t1", name: "One", artists: ["Ann"], collection: "Disc",
                              duration: 61.5, artwork: URL(string: "https://i.scdn.co/a")),
            isPlaying: true, position: 12.5, readAt: Date(timeIntervalSince1970: 9), volume: 60, isShuffling: true, repeats: .off))
    }

    @Test func asksForTheSongOnlyWhenItChanged() throws {
        let known = try events.playback(known: nil)?.item
        app.log = []
        #expect(try events.playback(known: known)?.item == known)
        #expect(app.log == ["get pPlS", "get pTrk/ID  ", "get pPos", "get pVol", "get pShu", "get pRep"])
    }

    @Test func knowsPausedAndStopped() throws {
        app.values["pPlS"] = .init(enumCode: code("kPSp"))
        #expect(try events.playback(known: nil)?.isPlaying == false)
        app.values["pPlS"] = .init(enumCode: code("kPSS"))
        #expect(try events.playback(known: nil) == nil)
    }

    @Test func recognizesEpisodesFilesAndAdvertisements() throws {
        app.values["pTrk/ID  "] = .init(string: "spotify:episode:e")
        #expect(try events.playback(known: nil)?.item?.kind == .episode)
        app.values["pTrk/ID  "] = .init(string: "spotify:local:a:b:c:61")
        app.values["pTrk/aUrl"] = .init(typeCode: code("msng")) // "missing value"
        let file = try #require(try events.playback(known: nil)?.item)
        #expect(file.kind == .track && file.id == nil && file.artwork == nil)
        app.values["pTrk/ID  "] = .init(string: "spotify:ad:x")
        let ad = try #require(try events.playback(known: nil))
        #expect(ad.item == nil && ad.isPlaying)
        #expect(ad.limits == [.seek, .next, .previous])
    }

    @Test func sendsCommands() throws {
        for command in [SpotifyCommand.resume, .pause, .next, .previous, .seek(30), .volume(45), .shuffle(false), .repeats(.track), .repeats(.off),
                        .play(.init(uri: "spotify:track:a", context: "spotify:album:b", index: 2)), .play(.init(uri: "spotify:track:a"))] {
            try events.perform(command)
        }
        #expect(app.log == ["spfyPlay", "spfyPaus", "spfyNext", "spfyPrev", "set pPos 30", "set pVol 45", "set pShu false",
                            "set pRep true", "set pRep false", "spfyPCtx spotify:track:a spotify:album:b", "spfyPCtx spotify:track:a"])
    }

    @Test func tellsRefusalsApart() {
        app.refusal = -1743
        #expect(throws: SpotifyAppError.notPermitted) { try events.playback(known: nil) }
        app.refusal = -600
        #expect(throws: SpotifyAppError.closed) { try events.playback(known: nil) }
        app.refusal = -1712
        #expect(throws: SpotifyAppError.notAnswering) { try events.perform(.next) }
    }
}
