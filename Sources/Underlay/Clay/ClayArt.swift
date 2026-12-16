import AppKit
import UnderlayCore

/// Clay's pictures inside the app. His art was taken out on 2026-12-16 until new art is made in Rive (the old files are in git
/// history, in Assets/Clay at a2f3192), so the app has none of his pictures: the window's corner shows `standIn`, a plain gray shape
/// drawn here (glass in Translucent), and a Rive file, inside the app or in Clay's folder, still plays over it.
@MainActor
enum ClayArt {
    private static let folder = Bundle.main.resourceURL?.appending(path: "Clay", directoryHint: .isDirectory)

    /// The size of the Rive artboard, which the corner keeps.
    static let size = (width: 400, height: 620)

    /// Clay in the season's outfit, the size of the Rive artboard, from `Clay/still` inside the app: none since 2026-12-16.
    static func still(_ season: Season) -> CGImage? {
        guard let url = folder?.appending(path: "still/\(season.rawValue).png") else { return nil }
        return NSImage(contentsOf: url)?.cgImage(forProposedRect: nil, context: nil, hints: nil)
    }

    /// What the corner shows without a picture of him: a gray rounded shape standing on its bottom edge, the size of the Rive
    /// artboard, the same in every season.
    static func picture(_ season: Season) -> CGImage { still(season) ?? standIn }

    static let standIn: CGImage = {
        let (w, h) = size
        let context = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        let shape = CGPath(roundedRect: CGRect(x: 90, y: 0, width: 220, height: 400), cornerWidth: 110, cornerHeight: 110, transform: nil)
        context.addPath(shape)
        context.setFillColor(CGColor(srgbRed: 0.56, green: 0.56, blue: 0.58, alpha: 0.75))
        context.fillPath()
        return context.makeImage()!
    }()

    /// The Rive file inside the app, if the build had one.
    static var bundledRive: URL? { folder?.appending(path: ClayRive.fileName) }

    /// The season Clay dresses for: the decorations' when they show one, else the date's.
    static func season(_ decorations: Decorations) -> Season {
        decorations.current ?? Decorations.date.current ?? .winter
    }
}
