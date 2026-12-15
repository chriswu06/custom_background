import AppKit

/// Glass Clay, made from a still picture of him: the window's glass in his shape, tinted with the season's lights, with a bright rim,
/// a soft sheen at the upper left, and his lines and light parts (glasses, pom-pom, scarf) etched in so that he still reads as Clay.
/// Needs no Rive: it is the glass Clay until a Rive file has its own, and the still one with Reduce Motion.
enum ClayGlass {
    struct Layers {
        /// Opaque where Clay is: what the glass is cut to.
        let mask: NSImage
        /// Drawn over the glass.
        let overlay: NSImage
    }

    /// `lights`: from the upper left to the lower right, as in `GlassPalette`.
    static func layers(from still: CGImage, lights: [NSColor], size: NSSize) -> Layers? {
        let w = still.width, h = still.height
        guard w > 4, h > 4, let space = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
        var px = [UInt8](repeating: 0, count: w * h * 4)
        guard let reader = CGContext(data: &px, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: space,
                                     bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        reader.draw(still, in: CGRect(x: 0, y: 0, width: w, height: h))
        // Rows from the top, as the pixels are in memory.
        let alpha = (0..<(w * h)).map { Double(px[$0 * 4 + 3]) / 255 }
        let lum = (0..<(w * h)).map { i -> Double in
            let a = alpha[i]
            guard a > 0 else { return 1 }
            return (0.299 * Double(px[i * 4]) + 0.587 * Double(px[i * 4 + 1]) + 0.114 * Double(px[i * 4 + 2])) / 255 / a
        }
        // The rim: what an inset of the shape leaves, softened.
        let inset = erode(erode(erode(alpha, w, h), w, h), w, h)
        let rim = blur(zip(alpha, inset).map { max($0 - $1, 0) }, w, h)
        let tints = lights.compactMap { $0.usingColorSpace(.sRGB) }.map { [$0.redComponent, $0.greenComponent, $0.blueComponent].map(Double.init) }
        let first = tints.first ?? [1, 1, 1], last = tints.last ?? first

        var mask = [UInt8](repeating: 0, count: w * h * 4)
        var over = [UInt8](repeating: 0, count: w * h * 4)
        for y in 0..<h {
            for x in 0..<w {
                let i = y * w + x, a = alpha[i]
                mask[i * 4 + 3] = UInt8(a * 255)
                guard a > 0 || rim[i] > 0 else { continue }
                let u = Double(x) / Double(w), v = Double(y) / Double(h)
                // Straight colour and coverage, built up from the back.
                var color = [0.0, 0.0, 0.0], cover = 0.0
                func paint(_ c: [Double], _ amount: Double) {
                    guard amount > 0 else { return }
                    let k = min(amount, 1)
                    let total = k + cover * (1 - k)
                    for n in 0..<3 { color[n] = (c[n] * k + color[n] * cover * (1 - k)) / total }
                    cover = total
                }
                let t = min(max((u + v) / 2, 0), 1)
                paint((0..<3).map { first[$0] * (1 - t) + last[$0] * t }, 0.26 * a)
                // A sheen from the upper left.
                let d = hypot((u - 0.32) / 0.5, (v - 0.22) / 0.35)
                paint([1, 1, 1], 0.22 * a * max(0, 1 - d))
                // Lines: the darkest ink, as smoked glass.
                paint([0.08, 0.06, 0.1], 0.62 * a * smooth(0.40, 0.16, lum[i]))
                // The light parts, frosted white.
                paint([1, 1, 1], 0.7 * a * smooth(0.70, 0.86, lum[i]))
                // The rim, brighter at the top, where the light comes from.
                paint([1, 1, 1], min(rim[i] * 1.6, 1) * (0.45 + 0.45 * (1 - v)))
                for n in 0..<3 { over[i * 4 + n] = UInt8(min(color[n] * cover, 1) * 255) }
                over[i * 4 + 3] = UInt8(min(cover, 1) * 255)
            }
        }
        guard let maskImage = image(mask, w, h, space, size), let overlay = image(over, w, h, space, size) else { return nil }
        return Layers(mask: maskImage, overlay: overlay)
    }

    private static func smooth(_ from: Double, _ to: Double, _ x: Double) -> Double {
        let t = min(max((x - from) / (to - from), 0), 1)
        return t * t * (3 - 2 * t)
    }

    private static func erode(_ a: [Double], _ w: Int, _ h: Int) -> [Double] {
        var out = a
        for y in 0..<h { for x in 0..<w {
            var m = a[y * w + x]
            if x > 0 { m = min(m, a[y * w + x - 1]) }
            if x < w - 1 { m = min(m, a[y * w + x + 1]) }
            if y > 0 { m = min(m, a[(y - 1) * w + x]) }
            if y < h - 1 { m = min(m, a[(y + 1) * w + x]) }
            out[y * w + x] = m
        }}
        return out
    }

    private static func blur(_ a: [Double], _ w: Int, _ h: Int) -> [Double] {
        var out = a
        for y in 1..<(h - 1) { for x in 1..<(w - 1) {
            var s = 0.0
            for dy in -1...1 { for dx in -1...1 { s += a[(y + dy) * w + x + dx] } }
            out[y * w + x] = s / 9
        }}
        return out
    }

    private static func image(_ straight: [UInt8], _ w: Int, _ h: Int, _ space: CGColorSpace, _ size: NSSize) -> NSImage? {
        // The pixels above are already premultiplied.
        guard let provider = CGDataProvider(data: Data(straight) as CFData),
              let cg = CGImage(width: w, height: h, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: w * 4, space: space,
                               bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue), provider: provider,
                               decode: nil, shouldInterpolate: true, intent: .defaultIntent) else { return nil }
        return NSImage(cgImage: cg, size: size)
    }
}
