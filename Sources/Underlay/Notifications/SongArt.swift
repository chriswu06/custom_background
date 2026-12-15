import Foundation
import UserNotifications
import UnderlayCore

/// The cover of the song a notice is about, for its notification: as Spotify serves it, unchanged.
enum SongArt {
    /// Covers are small; anything larger isn't one.
    static let largest = 5_000_000

    /// Nil when Underlay may not ask the Spotify app (it never asks for that here), the song has changed again, or the cover
    /// doesn't come within `limit`.
    static func attachment(for notice: Notice, within limit: Duration) async -> UNNotificationAttachment? {
        let file = await withTaskGroup(of: URL?.self) { group in
            group.addTask { await coverFile(for: notice) }
            group.addTask { try? await Task.sleep(for: limit); return nil }
            let first = await group.next() ?? nil
            group.cancelAll()
            return first
        }
        return file.flatMap { try? UNNotificationAttachment(identifier: "cover", url: $0) }
    }

    private static func coverFile(for notice: Notice) async -> URL? {
        guard notice.kind == .spotify,
              let item = await LocalSpotify.playbackWithoutAsking()?.item, item.name == notice.title,
              let url = item.artwork, url.scheme == "https",
              let (data, _) = try? await URLSession.underlay.data(from: url), data.count <= largest,
              !Task.isCancelled else { return nil }
        return CoverFile.write(data, in: FileManager.default.temporaryDirectory)
    }
}
