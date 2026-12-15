import AppKit

/// Glass Clay, made from a still picture of him: clear glass in his shape that the desktop shows through, with a faint tint of his
/// own colors (the orange coat, the beanie), a bright edge lit from the upper left and a thinner one where the light leaves at the
/// lower right, a streak of sheen across him, and his lines and light parts (glasses, pom-pom, scarf) etched in so that he still
/// reads as Clay. Needs no Rive: it is the glass Clay until a Rive file has its own, and the still one with Reduce Motion.
enum ClayGlass {
    struct Layers {
        /// Opaque where Clay is: what the glass is cut to.
        let mask: NSImage
        /// Drawn over the glass.
        let overlay: NSImage
    }

    /// How much the frost behind him counts: little, so that what is behind him still shows.
    static let frost: CGFloat = 0.32

    /// `lights`: from the upper left to the lower right, as in `GlassPalette`. They tint the glass only a little; his own colors more.
    static func layers(from still: CGImage, lights: [NSColor], size: NSSize) -> Layers? {
        let w = still.width, h = still.height
        guard w > 4, h > 4, let space = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
        var px = [UInt8](repeating: 0, count: w * h * 4)
        guard let reader = CGContext(data: &px, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: space,
                                     bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        reader.draw(still, in: CGRect(x: 0, y: 0, width: w, height: h))
        // Rows from the top, as the pixels are in memory.
        let alpha = (0..<(w * h)).map { Double(px[$0 * 4 + 3]) / 255 }
        let own = (0..<(w * h)).map { i -> [Double] in
            let a = alpha[i]
            guard a > 0 else { return [1, 1, 1] }
            return (0..<3).map { min(Double(px[i * 4 + $0]) / 255 / a, 1) }
        }
        let lum = own.map { 0.299 * $0[0] + 0.587 * $0[1] + 0.114 * $0[2] }
        // The edge: a thin line just inside the outline, and a softer band beside it.
        let thin = zip(alpha, erode(alpha, w, h)).map { max($0 - $1, 0) }
        let wide = blur(zip(alpha, erode(erode(erode(erode(erode(erode(alpha, w, h), w, h), w, h), w, h), w, h), w, h)).map { max($0 - $1, 0) }, w, h)
        // Which way the outline faces, from a softened copy of the shape: the gradient points inward.
        let soft = blur(blur(blur(alpha, w, h), w, h), w, h)
        let tints = lights.compactMap { $0.usingColorSpace(.sRGB) }.map { [$0.redComponent, $0.greenComponent, $0.blueComponent].map(Double.init) }
        let first = tints.first ?? [1, 1, 1], last = tints.last ?? first

        var mask = [UInt8](repeating: 0, count: w * h * 4)
        var over = [UInt8](repeating: 0, count: w * h * 4)
        for y in 0..<h {
            for x in 0..<w {
                let i = y * w + x, a = alpha[i]
                mask[i * 4 + 3] = UInt8(a * 255)
                guard a > 0 else { continue }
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
                // The season's lights, barely.
                let t = min(max((u + v) / 2, 0), 1)
                paint((0..<3).map { first[$0] * (1 - t) + last[$0] * t }, 0.06 * a)
                // His own colors, as stained glass: lighter and faint, a little stronger where they are deep (the coat, the beanie).
                let c = own[i], mean = (c[0] + c[1] + c[2]) / 3
                let saturation = (c.max()! - c.min()!)
                // A little more saturated than he is, so that a faint layer still reads as orange and not as brown.
                paint(c.map { min(max(mean + ($0 - mean) * 1.35 + 0.06, 0), 1) }, a * (0.08 + 0.2 * saturation))
                // Lines, the darkest ink, as smoked glass; the light parts frosted white.
                paint([0.1, 0.08, 0.12], 0.42 * a * smooth(0.40, 0.16, lum[i]))
                paint([1, 1, 1], 0.24 * a * smooth(0.72, 0.9, lum[i]))
                // A streak of sheen from the upper right down to the left, and a soft glow at the upper left.
                let streak = (u * 0.9 + v) - 0.62
                paint([1, 1, 1], a * (0.26 * exp(-streak * streak / 0.0035) + 0.12 * exp(-(streak - 0.14) * (streak - 0.14) / 0.0012)))
                let d = hypot((u - 0.3) / 0.45, (v - 0.2) / 0.3)
                paint([1, 1, 1], 0.1 * a * max(0, 1 - d))
                // The edge: bright where it faces the light at the upper left, thinner where it faces away.
                let gx = soft[i + (x < w - 1 ? 1 : 0)] - soft[i - (x > 0 ? 1 : 0)]
                let gy = soft[i + (y < h - 1 ? w : 0)] - soft[i - (y > 0 ? w : 0)]
                let length = hypot(gx, gy)
                let facing = length > 0.0001 ? (gx + gy) / (length * 2.0.squareRoot()) : 0
                let lit = max(facing, 0), away = max(-facing, 0)
                // A thin dark line all round, as the thickness of the glass bends the light, so that he reads on a light desktop too;
                // darker where the edge faces away.
                paint([0.12, 0.1, 0.14], min(wide[i] * (0.16 + 0.3 * away), 1))
                paint([1, 1, 1], min(thin[i] * (0.6 + 0.4 * lit) + wide[i] * (0.12 + 1.1 * lit), 1))
                paint([1, 0.97, 0.92], min(thin[i] * 0.35 * away, 1))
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
