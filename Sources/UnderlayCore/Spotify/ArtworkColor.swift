import Foundation

/// A color in sRGB, from 0 to 1, and the choice of one from an artwork.
public struct ArtworkColor: Equatable, Sendable {
    public let red, green, blue: Double

    public init(_ red: Double, _ green: Double, _ blue: Double) {
        (self.red, self.green, self.blue) = (red, green, blue)
    }

    /// #191414, which Spotify's guidelines give for when no color can be taken from the artwork.
    public static let spotifyBlack = ArtworkColor(25.0 / 255, 20.0 / 255, 20.0 / 255)

    /// The most common strong color of `pixels`, dark enough for white text.
    public static func background(for pixels: [ArtworkColor]) -> ArtworkColor {
        struct Bucket { var weight = 0.0, red = 0.0, green = 0.0, blue = 0.0 }
        var buckets = Array(repeating: Bucket(), count: 12)
        for pixel in pixels {
            let high = max(pixel.red, pixel.green, pixel.blue), range = high - min(pixel.red, pixel.green, pixel.blue)
            guard high > 0.1, range / high > 0.2 else { continue } // gray, or too dark to tell
            let sector: Double = switch high {
            case pixel.red: (pixel.green - pixel.blue) / range
            case pixel.green: 2 + (pixel.blue - pixel.red) / range
            default: 4 + (pixel.red - pixel.green) / range
            }
            let index = Int(((sector + 6) * 2).rounded()) % 12
            let weight = range // strong colors count more
            buckets[index].weight += weight
            buckets[index].red += pixel.red * weight
            buckets[index].green += pixel.green * weight
            buckets[index].blue += pixel.blue * weight
        }
        guard let best = buckets.max(by: { $0.weight < $1.weight }), best.weight > 0 else { return .spotifyBlack }
        var color = ArtworkColor(best.red / best.weight, best.green / best.weight, best.blue / best.weight)
        while color.contrastWithWhite < 7.5 { color = ArtworkColor(color.red * 0.92, color.green * 0.92, color.blue * 0.92) }
        return color
    }

    /// The WCAG contrast ratio, from 1 to 21.
    var contrastWithWhite: Double {
        func linear(_ value: Double) -> Double { value <= 0.04045 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4) }
        return 1.05 / (0.2126 * linear(red) + 0.7152 * linear(green) + 0.0722 * linear(blue) + 0.05)
    }
}
