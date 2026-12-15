import Foundation
import Testing
@testable import UnderlayCore

@Suite struct WallpaperLookTests {
    private typealias Pixel = WallpaperLook.Pixel

    private func pixels(_ parts: [(Pixel, Int)]) -> [Pixel] { parts.flatMap { Array(repeating: $0.0, count: $0.1) } }

    private func hue(_ hex: UInt32) -> Double {
        WallpaperLook.hsv(Pixel(red: Double(hex >> 16 & 255) / 255, green: Double(hex >> 8 & 255) / 255, blue: Double(hex & 255) / 255)).hue
    }

    @Test func aNightSkyIsDarkAndABeachIsLight() {
        let night = WallpaperLook(pixels: pixels([(Pixel(red: 0.05, green: 0.06, blue: 0.2), 90), (Pixel(red: 0.9, green: 0.9, blue: 0.8), 10)]))
        let beach = WallpaperLook(pixels: pixels([(Pixel(red: 0.95, green: 0.88, blue: 0.7), 60), (Pixel(red: 0.4, green: 0.75, blue: 0.95), 40)]))
        #expect(night?.isDark == true)
        #expect(beach?.isDark == false)
    }

    @Test func noPixelsIsNoLook() {
        #expect(WallpaperLook(pixels: []) == nil)
    }

    @Test func theLightsAreTheWallpapersColorsStrongestFirst() throws {
        let look = try #require(WallpaperLook(pixels: pixels([
            (Pixel(red: 0.1, green: 0.3, blue: 0.8), 60), // blue
            (Pixel(red: 0.9, green: 0.4, blue: 0.1), 30), // orange
            (Pixel(red: 0.2, green: 0.7, blue: 0.3), 10), // green
        ])))
        #expect(look.lights.count == 3)
        #expect(abs(hue(look.lights[0]) - WallpaperLook.hsv(Pixel(red: 0.1, green: 0.3, blue: 0.8)).hue) < 0.03)
        #expect(abs(hue(look.lights[1]) - WallpaperLook.hsv(Pixel(red: 0.9, green: 0.4, blue: 0.1)).hue) < 0.03)
    }

    @Test func theLightsAreBrightEnoughToGlow() throws {
        let look = try #require(WallpaperLook(pixels: pixels([(Pixel(red: 0.15, green: 0.1, blue: 0.3), 100)])))
        for light in look.lights {
            let (_, saturation, value) = WallpaperLook.hsv(Pixel(red: Double(light >> 16 & 255) / 255, green: Double(light >> 8 & 255) / 255,
                                                                  blue: Double(light & 255) / 255))
            #expect(value > 0.9 && saturation >= 0.5)
        }
    }

    @Test func oneColorGivesThreeNeighboringLights() throws {
        let look = try #require(WallpaperLook(pixels: pixels([(Pixel(red: 0.8, green: 0.2, blue: 0.4), 100)])))
        #expect(look.lights.count == 3 && Set(look.lights).count == 3)
    }

    @Test func aGrayWallpaperHasNoColors() throws {
        let look = try #require(WallpaperLook(pixels: pixels([(Pixel(red: 0.3, green: 0.3, blue: 0.3), 80), (Pixel(red: 0.7, green: 0.7, blue: 0.7), 20)])))
        #expect(look.lights.isEmpty && look.isDark)
    }

    @Test func aSpeckOfColorIsADetail() throws {
        let look = try #require(WallpaperLook(pixels: pixels([(Pixel(red: 0.5, green: 0.5, blue: 0.5), 995), (Pixel(red: 1, green: 0, blue: 0), 5)])))
        #expect(look.lights.isEmpty)
    }
}
