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

    /// Clay in the season's outfit, black on clear, for macOS to color for a light or dark menu bar. 18 points high.
    static func menuBarGlyph(_ season: Season) -> NSImage? {
        guard let base = folder?.appending(path: "menubar", directoryHint: .isDirectory) else { return nil }
        let reps = ["", "@2x"].compactMap { NSImageRep(contentsOf: base.appending(path: "\(season.rawValue)\($0).png")) }
        guard let one = reps.first else { return nil }
        let image = NSImage(size: NSSize(width: one.pixelsWide, height: one.pixelsHigh))
        for rep in reps {
            // Each picture stands for the same size in points.
            rep.size = image.size
            image.addRepresentation(rep)
        }
        image.isTemplate = true
        image.accessibilityDescription = "Underlay"
        return image
    }

    /// The season Clay dresses for: the decorations' when they show one, else the date's.
    static func season(_ decorations: Decorations) -> Season {
        decorations.current ?? Decorations.date.current ?? .winter
    }
}
