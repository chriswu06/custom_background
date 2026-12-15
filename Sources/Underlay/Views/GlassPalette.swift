import AppKit
import SwiftUI
import UnderlayCore

/// The three lights in Front's glass, one set for each season, drawn from the colors of the app icon. They tint the glass and
/// the line under the header, and the selected tab.
struct GlassPalette: Equatable {
    /// From the upper left, the right and the lower right.
    let lights: [NSColor]

    static func of(_ season: Season) -> GlassPalette {
        switch season {
        // Ice, indigo and violet: an aurora.
        case .winter: GlassPalette(lights: [rgb(0x35C8F5), rgb(0x5B5BEA), rgb(0xB26AF0)])
        case .spring: GlassPalette(lights: [rgb(0x3FD6A0), rgb(0xFF86BC), rgb(0xA98BFF)])
        case .summer: GlassPalette(lights: [rgb(0xFFB547), rgb(0xFF6A7E), rgb(0x22C3C9)])
        case .fall: GlassPalette(lights: [rgb(0xFF9F43), rgb(0xE5534B), rgb(0x9050D0)])
        }
    }

    /// The wallpaper's colors; nil for a wallpaper without them.
    init?(wallpaper look: WallpaperLook) {
        guard look.lights.count >= 3 else { return nil }
        lights = look.lights.prefix(3).map(Self.rgb)
    }

    init(lights: [NSColor]) { self.lights = lights }

    /// Today's, here.
    @MainActor static var today: GlassPalette { of(Decorations.date.current ?? .winter) }

    var colors: [Color] { lights.map(Color.init(nsColor:)) }

    /// For the selected tab and other small things in the palette's light.
    var gradient: LinearGradient { LinearGradient(colors: [colors[0], colors[1]], startPoint: .topLeading, endPoint: .bottomTrailing) }

    private static func rgb(_ hex: UInt32) -> NSColor {
        NSColor(srgbRed: CGFloat(hex >> 16 & 255) / 255, green: CGFloat(hex >> 8 & 255) / 255, blue: CGFloat(hex & 255) / 255, alpha: 1)
    }
}
