import Foundation

/// Reads what the Spotify app broadcasts to every app when it starts, pauses or changes a song.
public struct SongWatch {
    private var lastID: String?

    public init() {}

    public mutating func update(_ info: [AnyHashable: Any], now: Date) -> Notice? {
        guard info["Player State"] as? String == "Playing", let id = info["Track ID"] as? String else { return nil }
        defer { lastID = id }
        // Without an earlier song to compare with, only one that just began is new.
        let isNew = lastID.map { $0 != id } ?? (((info["Playback Position"] as? Double) ?? .infinity) < 3)
        guard isNew, let name = info["Name"] as? String, !name.isEmpty else { return nil }
        let details = ["Artist", "Album"].compactMap { info[$0] as? String }.filter { !$0.isEmpty }
        return Notice(id: "spotify", kind: .spotify, title: name, body: details.joined(separator: " · "), date: now,
                      target: .panel(.spotify, item: nil))
    }
}
