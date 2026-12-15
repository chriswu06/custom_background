import Foundation

/// What the wallpaper behind the window looks like, for Match wallpaper: whether it is dark, and the three colors it is most made of,
/// bright enough to glow through Front's glass. Worked out from a few hundred of its pixels.
public struct WallpaperLook: Equatable, Sendable {
    public struct Pixel: Equatable, Sendable {
        public var red, green, blue: Double
        public init(red: Double, green: Double, blue: Double) { (self.red, self.green, self.blue) = (red, green, blue) }
    }

    public let isDark: Bool
    /// As 0xRRGGBB, the strongest first. Empty for a wallpaper without color, such as a gray one.
    public let lights: [UInt32]

    /// Nil without pixels.
    public init?(pixels: [Pixel]) {
        guard !pixels.isEmpty else { return nil }
        let luma = pixels.reduce(0) { $0 + 0.299 * $1.red + 0.587 * $1.green + 0.114 * $1.blue } / Double(pixels.count)
        isDark = luma < 0.5
        lights = Self.lights(of: pixels)
    }

    private static let bins = 12

    /// The most present hues, at least two bins apart, each the mean of its pixels, made vivid.
    private static func lights(of pixels: [Pixel]) -> [UInt32] {
        var weight = [Double](repeating: 0, count: bins), sums = [(Double, Double, Double)](repeating: (0, 0, 0), count: bins)
        for pixel in pixels {
            let (hue, saturation, value) = hsv(pixel)
            guard saturation > 0.18, value > 0.18 else { continue }
            let bin = min(bins - 1, Int(hue * Double(bins))), strength = saturation * value
            weight[bin] += strength
            sums[bin].0 += pixel.red * strength
            sums[bin].1 += pixel.green * strength
            sums[bin].2 += pixel.blue * strength
        }
        // A hue that only a few pixels have is a detail, not the wallpaper's color.
        let least = 0.01 * Double(pixels.count)
        var chosen: [Int] = []
        for bin in weight.indices.sorted(by: { weight[$0] > weight[$1] }) where weight[bin] > least && chosen.count < 3 {
            if chosen.allSatisfy({ distance($0, bin) >= 2 }) { chosen.append(bin) }
        }
        guard !chosen.isEmpty else { return [] }
        var colors = chosen.map { bin in
            vivid(Pixel(red: sums[bin].0 / weight[bin], green: sums[bin].1 / weight[bin], blue: sums[bin].2 / weight[bin]))
        }
        // One or two hues: their neighbors on the color wheel, so the lights still differ.
        let (hue, saturation, _) = hsv(colors[0].pixel)
        var turn = 1
        while colors.count < 3 {
            let shifted = (hue + Double(turn) * 0.09).truncatingRemainder(dividingBy: 1)
            colors.append(vivid(rgb(hue: shifted < 0 ? shifted + 1 : shifted, saturation: saturation, value: 1)))
            turn = turn > 0 ? -turn : -turn + 1
        }
        return colors.map(\.hex)
    }

    private static func distance(_ a: Int, _ b: Int) -> Int {
        let d = abs(a - b)
        return min(d, bins - d)
    }

    /// Bright and saturated enough to be a light.
    private static func vivid(_ pixel: Pixel) -> (pixel: Pixel, hex: UInt32) {
        let (hue, saturation, _) = hsv(pixel)
        let color = rgb(hue: hue, saturation: min(0.85, max(0.55, saturation)), value: 0.96)
        let hex = [color.red, color.green, color.blue].reduce(UInt32(0)) { $0 << 8 | UInt32(($1 * 255).rounded()) }
        return (color, hex)
    }

    static func hsv(_ pixel: Pixel) -> (hue: Double, saturation: Double, value: Double) {
        let high = max(pixel.red, pixel.green, pixel.blue), low = min(pixel.red, pixel.green, pixel.blue), range = high - low
        guard high > 0 else { return (0, 0, 0) }
        guard range > 0 else { return (0, 0, high) }
        var hue = switch high {
        case pixel.red: (pixel.green - pixel.blue) / range
        case pixel.green: 2 + (pixel.blue - pixel.red) / range
        default: 4 + (pixel.red - pixel.green) / range
        }
        hue /= 6
        if hue < 0 { hue += 1 }
        return (hue, range / high, high)
    }

    static func rgb(hue: Double, saturation: Double, value: Double) -> Pixel {
        let sector = hue * 6, index = Int(sector) % 6, part = sector - Double(Int(sector))
        let p = value * (1 - saturation), q = value * (1 - saturation * part), t = value * (1 - saturation * (1 - part))
        return switch index {
        case 0: Pixel(red: value, green: t, blue: p)
        case 1: Pixel(red: q, green: value, blue: p)
        case 2: Pixel(red: p, green: value, blue: t)
        case 3: Pixel(red: p, green: q, blue: value)
        case 4: Pixel(red: t, green: p, blue: value)
        default: Pixel(red: value, green: p, blue: q)
        }
    }
}
