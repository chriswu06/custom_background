import AppKit
import UnderlayCore

/// App icons as ready-made pictures, so that scrolling never waits for an icon file.
@MainActor
final class AppIcons {
    /// In points.
    static let size: CGFloat = 64

    private struct Key: Hashable {
        let path: String
        let modified: Date?
    }

    private var images: [Key: CGImage] = [:]
    private let loader = AppIconLoader()

    func cached(_ app: InstalledApp) -> CGImage? { images[key(app)] }

    /// Nil if the icon is no longer needed by the time its turn comes.
    func load(_ app: InstalledApp) async -> CGImage? {
        if let image = cached(app) { return image }
        guard let image = await loader.draw(app.url, pixels: Int(Self.size) * 2) else { return nil }
        images[key(app)] = image
        return image
    }

    private func key(_ app: InstalledApp) -> Key { Key(path: app.url.path, modified: app.modified) }
}

/// Draws one icon at a time, away from the main thread.
private actor AppIconLoader {
    func draw(_ app: URL, pixels: Int) -> CGImage? {
        guard !Task.isCancelled,
              let context = CGContext(data: nil, width: pixels, height: pixels, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        let frame = NSRect(x: 0, y: 0, width: pixels, height: pixels)
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
        // The icon of a link, which is what Safari is, has an arrow on it.
        NSWorkspace.shared.icon(forFile: app.resolvingSymlinksInPath().path).draw(in: frame)
        return context.makeImage()
    }
}
