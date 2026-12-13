import Foundation

public enum Lyrics: Equatable, Sendable {
    case timed(TimedLyrics)
    case plain([String])
    case instrumental
}

enum LyricsError: Error, Equatable {
    /// The server wants no requests before this time.
    case busy(until: Date)
    case http(Int)
}

/// Looks lyrics up at LRCLIB (https://lrclib.net/docs), which is free and open to every app.
public actor LyricsClient {
    /// They ask for a short break between requests.
    private static let gap = Duration.milliseconds(300)

    private let transport: any HTTPTransport
    private let userAgent: String
    private let now: @Sendable () -> Date
    private let sleep: @Sendable (Duration) async throws -> Void
    private var busyUntil: Date?

    public init(transport: any HTTPTransport, version: String, now: @escaping @Sendable () -> Date = Date.init,
                sleep: @escaping @Sendable (Duration) async throws -> Void = { try await Task.sleep(for: $0) }) {
        self.transport = transport
        userAgent = "Underlay/\(version)"
        self.now = now
        self.sleep = sleep
    }

    /// Nil if LRCLIB has none for this song.
    func lyrics(for song: SpotifyItem) async throws -> Lyrics? {
        // Skipping through songs must not ask for each of them.
        try await sleep(Self.gap)
        let artist = song.artists.joined(separator: ", ")
        var exact = [("track_name", song.name), ("artist_name", artist)]
        // Outside this range the server refuses the request.
        if let duration = song.duration, (1...3600).contains(duration.rounded()) { exact.append(("duration", "\(Int(duration.rounded()))")) }

        if let album = song.collection, !album.isEmpty {
            if let record: Record = try await get("get", exact + [("album_name", album)]) { return record.lyrics }
            try await sleep(Self.gap)
        }
        if let record: Record = try await get("get", exact) { return record.lyrics }
        try await sleep(Self.gap)
        let found: [Record] = try await get("search", [("track_name", song.name), ("artist_name", song.artists.first ?? artist)]) ?? []
        let fitting = found.filter { $0.fits(song) }.compactMap(\.lyrics)
        return fitting.first { if case .timed = $0 { true } else { false } } ?? fitting.first
    }

    /// Nil for "not found".
    private func get<Value: Decodable>(_ path: String, _ query: [(String, String)]) async throws -> Value? {
        if let busyUntil, busyUntil > now() { throw LyricsError.busy(until: busyUntil) }
        var address = URLComponents(string: "https://lrclib.net/api/\(path)")!
        address.queryItems = query.map { URLQueryItem(name: $0.0, value: $0.1) }
        address.percentEncodedQuery = address.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        var request = URLRequest(url: address.url!)
        request.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        let (data, response) = try await transport.send(request)
        switch response.statusCode {
        case 200: return try JSONDecoder().decode(Value.self, from: data)
        case 404: return nil
        case 429, 503:
            // A little longer than asked, so that not everybody comes back at the same moment.
            let until = now().addingTimeInterval((retryAfter(response) ?? 30) * Double.random(in: 1...1.3))
            busyUntil = until
            throw LyricsError.busy(until: until)
        default: throw LyricsError.http(response.statusCode)
        }
    }

    private struct Record: Decodable {
        let trackName, artistName, plainLyrics, syncedLyrics: String?
        let duration: Double?
        let instrumental: Bool?

        var lyrics: Lyrics? {
            if instrumental == true { return .instrumental }
            if let syncedLyrics, let timed = TimedLyrics(lrc: syncedLyrics) { return .timed(timed) }
            let lines = (plainLyrics ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                .components(separatedBy: .newlines).map { $0.trimmingCharacters(in: .whitespaces) }
            return lines == [""] ? nil : .plain(lines)
        }

        func fits(_ song: SpotifyItem) -> Bool {
            guard let trackName, let artistName, Self.plain(trackName) == Self.plain(song.name) else { return false }
            if let wanted = song.duration, abs((duration ?? 0) - wanted) > 2.5 { return false } // both may be rounded
            return [song.artists.joined(separator: ", "), song.artists.first ?? ""].map(Self.plain).contains(Self.plain(artistName))
        }

        private static func plain(_ text: String) -> String {
            text.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
                .split(whereSeparator: \.isWhitespace).joined(separator: " ")
        }
    }
}
