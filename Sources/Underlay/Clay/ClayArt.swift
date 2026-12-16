import AppKit
import UnderlayCore

/// Clay's pictures inside the app, from Assets/Clay, copied there by scripts/build-app.sh. A build run without the app around it
/// (`swift run`) has none: then the menu bar keeps its symbol and Clay stays away.
@MainActor
enum ClayArt {
    private static let folder = Bundle.main.resourceURL?.appending(path: "Clay", directoryHint: .isDirectory)

    /// Clay in the season's outfit, the size of the Rive artboard.
    static func still(_ season: Season) -> CGImage? {
        guard let url = folder?.appending(path: "still/\(season.rawValue).png") else { return nil }
        return NSImage(contentsOf: url)?.cgImage(forProposedRect: nil, context: nil, hints: nil)
    }

    /// The Rive file inside the app, if the build had one.
    static var bundledRive: URL? { folder?.appending(path: ClayRive.fileName) }

    /// The season Clay dresses for: the decorations' when they show one, else the date's.
    static func season(_ decorations: Decorations) -> Season {
        decorations.current ?? Decorations.date.current ?? .winter
    }
}
