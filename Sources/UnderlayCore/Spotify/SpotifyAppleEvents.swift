import Foundation

/// Reads and controls the Spotify app with the events of its scripting dictionary. They are built here rather
/// than by AppleScript because a script addresses the app by name, which starts it if it is closed. `target`
/// is a running process, so nothing can be started by accident.
public struct SpotifyAppleEvents {
    public typealias Send = (NSAppleEventDescriptor) throws -> NSAppleEventDescriptor

    private let target: NSAppleEventDescriptor
    private let now: Date
    private let send: Send

    public init(target: NSAppleEventDescriptor, now: Date = Date(),
                send: @escaping Send = { try $0.sendEvent(options: [.waitForReply, .neverInteract], timeout: 3) }) {
        self.target = target
        self.now = now
        self.send = send
    }

    public func playback(known: SpotifyItem?) throws -> SpotifyPlayback? {
        let state = try get(.playerState)?.enumCodeValue
        guard state == Code.playing || state == Code.paused, let uri = try text(.id) else { return nil }
        var limits: SpotifyLimits = []
        let item: SpotifyItem?
        if let known, known.uri == uri {
            item = known
        } else if let parsed = SpotifyURI(uri), parsed.kind != nil || uri.hasPrefix("spotify:local:") {
            item = SpotifyItem(
                kind: parsed.kind ?? .track, id: parsed.kind == nil ? nil : parsed.id, uri: uri, name: try text(.name) ?? "",
                artists: [try text(.artist) ?? ""].filter { !$0.isEmpty }, collection: try text(.album),
                // The dictionary says seconds, but Spotify answers in milliseconds.
                duration: try get(.duration).map { Double($0.int32Value) / 1000 },
                artwork: try text(.artwork).flatMap(URL.init).flatMap { $0.scheme == "https" ? $0 : nil })
        } else {
            item = nil // an advertisement
            limits = [.seek, .next, .previous]
        }
        return SpotifyPlayback(
            item: item, isPlaying: state == Code.playing, position: try get(.position)?.doubleValue ?? 0, readAt: now,
            volume: try get(.volume).map { Int($0.int32Value) }, isShuffling: try get(.shuffling)?.booleanValue ?? false,
            repeats: try get(.repeating)?.booleanValue == true ? .context : .off, limits: limits)
    }

    public func perform(_ command: SpotifyCommand) throws {
        switch command {
        case .resume: try run("Play")
        case .pause: try run("Paus")
        case .next: try run("Next")
        case .previous: try run("Prev")
        case .seek(let seconds): try set(.position, .init(double: seconds))
        case .volume(let percent): try set(.volume, .init(int32: Int32(percent)))
        case .shuffle(let isOn): try set(.shuffling, .init(boolean: isOn))
        case .repeats(let mode): try set(.repeating, .init(boolean: mode != .off))
        case .play(let request):
            var parameters = ["----": NSAppleEventDescriptor(string: request.uri)]
            if let context = request.context { parameters["cotx"] = NSAppleEventDescriptor(string: context) }
            try run("PCtx", parameters)
        }
    }

    // MARK: Events

    /// The four-letter codes of the dictionary.
    private enum Property: String {
        case playerState = "pPlS", position = "pPos", volume = "pVol", shuffling = "pShu", repeating = "pRep", currentTrack = "pTrk"
        case id = "ID  ", name = "pnam", artist = "pArt", album = "pAlb", duration = "pDur", artwork = "aUrl"

        var isOfTrack: Bool {
            switch self {
            case .id, .name, .artist, .album, .duration, .artwork: true
            default: false
            }
        }
    }

    private enum Code {
        static let playing = fourCharCode("kPSP")
        static let paused = fourCharCode("kPSp")
    }

    private func get(_ property: Property) throws -> NSAppleEventDescriptor? {
        let reply = try deliver("core", "getd", ["----": Self.specifier(property)])
        guard let value = reply.paramDescriptor(forKeyword: fourCharCode("----")) else { return nil }
        // "missing value" comes as the name of a type.
        return value.descriptorType == fourCharCode("type") ? nil : value
    }

    private func text(_ property: Property) throws -> String? { try get(property)?.stringValue }

    private func set(_ property: Property, _ value: NSAppleEventDescriptor) throws {
        _ = try deliver("core", "setd", ["----": Self.specifier(property), "data": value])
    }

    private func run(_ command: String, _ parameters: [String: NSAppleEventDescriptor] = [:]) throws {
        _ = try deliver("spfy", command, parameters)
    }

    /// "The … of the current track" or "the … of the application".
    private static func specifier(_ property: Property) -> NSAppleEventDescriptor {
        let record = NSAppleEventDescriptor.record()
        record.setDescriptor(.init(typeCode: fourCharCode("prop")), forKeyword: fourCharCode("want"))
        record.setDescriptor(.init(enumCode: fourCharCode("prop")), forKeyword: fourCharCode("form"))
        record.setDescriptor(.init(typeCode: fourCharCode(property.rawValue)), forKeyword: fourCharCode("seld"))
        record.setDescriptor(property.isOfTrack ? specifier(.currentTrack) : .null(), forKeyword: fourCharCode("from"))
        return record.coerce(toDescriptorType: fourCharCode("obj ")) ?? record
    }

    private func deliver(_ eventClass: String, _ id: String, _ parameters: [String: NSAppleEventDescriptor]) throws -> NSAppleEventDescriptor {
        let event = NSAppleEventDescriptor(eventClass: fourCharCode(eventClass), eventID: fourCharCode(id), targetDescriptor: target,
                                           returnID: -1, transactionID: 0) // a new return ID, and no transaction
        for (keyword, value) in parameters { event.setParam(value, forKeyword: fourCharCode(keyword)) }
        let reply: NSAppleEventDescriptor
        do { reply = try send(event) } catch { throw Self.error((error as NSError).code) }
        switch reply.paramDescriptor(forKeyword: fourCharCode("errn"))?.int32Value ?? 0 {
        case 0: return reply
        case -1728 where id == "getd": return .record() // there is no such thing right now
        case let code: throw Self.error(Int(code))
        }
    }

    private static func error(_ code: Int) -> SpotifyAppError {
        switch code {
        case -1743, -1744: .notPermitted
        case -600, -609: .closed // no such process, or it just ended
        case -1712: .notAnswering
        default: .refused(code)
        }
    }
}

/// The number behind a code such as `pPlS`.
func fourCharCode(_ text: String) -> FourCharCode { text.utf8.reduce(0) { $0 << 8 | FourCharCode($1) } }
