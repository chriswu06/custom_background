import AppKit
import SwiftUI
import UnderlayCore

extension PanelID {
    /// The tab's own color: its icon when it is chosen, and what the tab draws with. A little brighter on dark glass.
    var tint: Color { Color(nsColor: nsTint) }

    var nsTint: NSColor {
        let (light, dark): (UInt32, UInt32) = switch self {
        case .calendar: (0xE5484D, 0xFF6B6F)
        case .journal: (0x3B5BA9, 0x8FA8F0)
        case .apps: (0x5F6B7A, 0xA7B1BF)
        case .notes: (0xC98A00, 0xF2C14E)
        case .calculator: (0xE07B00, 0xFFA94D)
        case .terminal: (0x2B8A5E, 0x5FD39A)
        case .messages: (0x2F9E5B, 0x5BD68A)
        case .calls: (0x2F9E5B, 0x5BD68A)
        case .gmail: (0xD93025, 0xFF7369)
        case .slack: (0x7A2A7E, 0xD08AD4)
        case .drive: (0x1A73E8, 0x6EA8FF)
        case .maps: (0x12907F, 0x4CD3C0)
        case .browser: (0x0A7CEB, 0x5AB0FF)
        case .github: (0x6E40C9, 0xB197FC)
        case .files: (0x2F7FD8, 0x74B0F5)
        case .weather: (0x0A93D1, 0x5CC8F5)
        case .news: (0xB42318, 0xFF8A80)
        case .focus: (0xE0533D, 0xFF8466)
        case .habits: (0x2F9E44, 0x69DB7C)
        case .screenTime: (0x6E56CF, 0xA594F9)
        case .photos: (0xD6336C, 0xF783AC)
        case .clipboard: (0x6B7280, 0xB0B6C1)
        case .vscode: (0x0B7BCB, 0x4FB3F6)
        case .claude: (0xC8643F, 0xE58A63)
        case .spotify: (0x1AA34A, 0x4ADE80)
        case .clock: (0xA8741A, 0xE7B861)
        case .controls: (0x2F6FED, 0x7AA7FF)
        case .mold: (0xAE3EC9, 0xDA77F2)
        }
        return NSColor(name: nil) { appearance in
            let isDark = appearance.bestMatch(from: [.aqua, .darkAqua, .vibrantLight, .vibrantDark]).map { $0 == .darkAqua || $0 == .vibrantDark } ?? false
            let value = isDark ? dark : light
            return NSColor(srgbRed: CGFloat(value >> 16 & 0xFF) / 255, green: CGFloat(value >> 8 & 0xFF) / 255, blue: CGFloat(value & 0xFF) / 255, alpha: 1)
        }
    }
}
