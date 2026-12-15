import Foundation
import UserNotifications
import UnderlayCore

/// Clay's round face, the picture beside the text of Underlay's notifications that have none of their own (a song keeps its cover).
/// The app icon on each notification is Clay already; this is the picture macOS shows at the other side.
enum ClayFace {
    /// From Assets/Clay/icons/notification, copied in by scripts/build-app.sh. Nil in a build without the app around it.
    static var bundled: URL? { Bundle.main.resourceURL?.appending(path: "Clay/face.png") }

    /// A copy in the temporary folder: macOS moves an attached file into its own store, and the one inside the app must stay where
    /// it is, or the app's signature breaks.
    static func attachment() -> UNNotificationAttachment? {
        guard let bundled, let data = try? Data(contentsOf: bundled),
              let copy = CoverFile.write(data, in: FileManager.default.temporaryDirectory) else { return nil }
        return try? UNNotificationAttachment(identifier: "clay", url: copy)
    }
}
