import AppKit
import SwiftUI
import UnderlayCore

/// Covers by address, in memory only.
@MainActor
final class ArtworkStore {
    struct Cover {
        let image: NSImage
        /// A dark color that goes with it.
        let color: ArtworkColor
    }

    private final class Box { let cover: Cover; init(_ cover: Cover) { self.cover = cover } }

    private let covers = NSCache<NSURL, Box>()

    init() { covers.countLimit = 300 }

    func known(_ url: URL?) -> Cover? { url.flatMap { covers.object(forKey: $0 as NSURL)?.cover } }

    func load(_ url: URL?) async -> Cover? {
        guard let url else { return nil }
        if let known = known(url) { return known }
        guard let (image, color) = await Self.fetch(url) else { return nil }
        let cover = Cover(image: NSImage(cgImage: image, size: NSSize(width: image.width, height: image.height)), color: color)
        covers.setObject(Box(cover), forKey: url as NSURL)
        return cover
    }

    private nonisolated static func fetch(_ url: URL) async -> (CGImage, ArtworkColor)? {
        let image: CGImage?
        if url.scheme == "demo" {
            image = DemoArtwork.draw(Int(url.lastPathComponent) ?? 0)
        } else if url.scheme == "https", let (data, _) = try? await URLSession.underlay.data(from: url),
                  let source = CGImageSourceCreateWithData(data as CFData, nil) {
            image = CGImageSourceCreateImageAtIndex(source, 0, nil)
        } else {
            image = nil
        }
        return image.map { ($0, ArtworkColor.background(for: pixels($0))) }
    }

    /// The colors of a small copy.
    private nonisolated static func pixels(_ image: CGImage) -> [ArtworkColor] {
        let side = 24
        var bytes = [UInt8](repeating: 0, count: side * side * 4)
        guard let space = CGColorSpace(name: CGColorSpace.sRGB) else { return [] }
        bytes.withUnsafeMutableBytes { buffer in
            let context = CGContext(data: buffer.baseAddress, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4, space: space,
                                    bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
            context?.draw(image, in: CGRect(x: 0, y: 0, width: side, height: side))
        }
        return stride(from: 0, to: bytes.count, by: 4).map {
            ArtworkColor(Double(bytes[$0]) / 255, Double(bytes[$0 + 1]) / 255, Double(bytes[$0 + 2]) / 255)
        }
    }
}

/// A cover as Spotify wants it shown: whole, unchanged and with slightly rounded corners.
struct SpotifyArtwork: View {
    let item: SpotifyItem?
    let store: ArtworkStore
    let side: CGFloat
    @State private var loaded: (url: URL, cover: ArtworkStore.Cover)?

    private var image: NSImage? {
        if let loaded, loaded.url == item?.artwork { return loaded.cover.image }
        return store.known(item?.artwork)?.image
    }

    var body: some View {
        Group {
            if let image {
                Image(nsImage: image).resizable().interpolation(.high).scaledToFit()
                    .clipShape(RoundedRectangle(cornerRadius: side < 64 ? 4 : 8))
            } else {
                RoundedRectangle(cornerRadius: side < 64 ? 4 : 8).fill(.gray.opacity(0.35))
                    .overlay { Image(systemName: symbol).font(.system(size: side * 0.4)).foregroundStyle(.secondary) }
            }
        }
        .frame(width: side, height: side)
        .accessibilityHidden(true)
        .task(id: item?.artwork) {
            let url = item?.artwork
            if let cover = await store.load(url), let url, !Task.isCancelled { loaded = (url, cover) }
        }
    }

    private var symbol: String {
        switch item?.kind {
        case .artist: "person.fill"
        case .show, .episode: "mic.fill"
        case .playlist: "music.note.list"
        case .track, .album, nil: "music.note"
        }
    }
}

/// Covers for music that doesn't exist.
private enum DemoArtwork {
    private static let palettes: [[(CGFloat, CGFloat, CGFloat)]] = [
        [(0.05, 0.28, 0.42), (0.97, 0.72, 0.35), (0.93, 0.42, 0.30)], [(0.36, 0.47, 0.22), (0.96, 0.90, 0.74), (0.83, 0.33, 0.24)],
        [(0.20, 0.13, 0.38), (0.75, 0.60, 0.95), (0.98, 0.88, 0.60)], [(0.80, 0.22, 0.36), (0.99, 0.80, 0.42), (0.25, 0.10, 0.22)],
        [(0.10, 0.36, 0.33), (0.90, 0.93, 0.80), (0.95, 0.60, 0.30)], [(0.13, 0.13, 0.17), (0.95, 0.80, 0.35), (0.40, 0.45, 0.55)],
    ]

    static func draw(_ number: Int) -> CGImage? {
        let side = 600.0, palette = palettes[number % palettes.count].map { CGColor(srgbRed: $0.0, green: $0.1, blue: $0.2, alpha: 1) }
        guard let context = CGContext(data: nil, width: Int(side), height: Int(side), bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        context.setFillColor(palette[0])
        context.fill(CGRect(x: 0, y: 0, width: side, height: side))
        context.setFillColor(palette[1])
        context.fillEllipse(in: CGRect(x: 90 + Double(number % 3) * 110, y: 220, width: 240, height: 240))
        context.setStrokeColor(palette[2])
        context.setLineWidth(22)
        for line in 0..<4 {
            let y = 40 + Double(line) * 48
            context.move(to: CGPoint(x: 0, y: y))
            context.addCurve(to: CGPoint(x: side, y: y), control1: CGPoint(x: 200, y: y + 130 - Double(number) * 24), control2: CGPoint(x: 400, y: y - 110))
            context.strokePath()
        }
        return context.makeImage()
    }
}
