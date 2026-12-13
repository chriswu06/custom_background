import AppKit
import SwiftTerm

/// Two sets of the sixteen colors programs use, for a light and a dark background.
struct TerminalColors {
    /// Lets a little of the window's blur through. Less than this and text gets hard to read.
    static let opacity = 0.88

    let background: NSColor
    let text: NSColor
    let selection: NSColor
    /// Black, red, green, yellow, blue, magenta, cyan, white, then the same brighter.
    let palette: [SwiftTerm.Color]

    static let dark = TerminalColors(
        background: hex(0x1E1E20), text: hex(0xE6E6E6), selection: hex(0x3F638B),
        palette: palette([0x3A3A3C, 0xFF6B60, 0x5FD068, 0xE5C04B, 0x6CA6FF, 0xDA8FFF, 0x5AC8D8, 0xC7C7CC,
                          0x7C7C80, 0xFF8A80, 0x84E08C, 0xFFD866, 0x93BEFF, 0xE8B3FF, 0x85DDE8, 0xFFFFFF]))

    static let light = TerminalColors(
        background: hex(0xFFFFFF), text: hex(0x1D1D1F), selection: hex(0xB3D7FF),
        palette: palette([0x1D1D1F, 0xC4281C, 0x1C7A2B, 0x8A6100, 0x0058D0, 0x9A34B8, 0x0A7284, 0xAEAEB2,
                          0x636366, 0xD9382B, 0x248A3D, 0x9C6F00, 0x1A6FE8, 0xAF52DE, 0x0E8499, 0xE5E5EA]))

    private static func palette(_ values: [UInt32]) -> [SwiftTerm.Color] { values.map { SwiftTerm.Color(nsColor: hex($0)) } }

    private static func hex(_ value: UInt32) -> NSColor {
        func part(_ shift: UInt32) -> CGFloat { CGFloat((value >> shift) & 0xFF) / 255 }
        return NSColor(srgbRed: part(16), green: part(8), blue: part(0), alpha: 1)
    }
}
