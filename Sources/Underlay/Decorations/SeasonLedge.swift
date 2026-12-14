import SwiftUI
import UnderlayCore

/// What lies or grows on the top edge of something in a panel, like on the row of tabs.
struct SeasonLedge: NSViewRepresentable {
    static let height: CGFloat = 18

    let season: Season

    func makeNSView(context: Context) -> DecorationView { DecorationView(choice: .off, kind: .ledge) }

    func updateNSView(_ view: DecorationView, context: Context) {
        view.choice = Decorations(rawValue: season.rawValue) ?? .off
        view.isShown = true
    }

    static func dismantleNSView(_ view: DecorationView, coordinator: ()) { view.isShown = false }
}

extension Season {
    /// The color of its light.
    var light: Int {
        switch self {
        case .winter: 0x8FC3FF
        case .spring: 0xFF9DBF
        case .summer: 0xFFC247
        case .fall: 0xEC7A35
        }
    }

    /// Colors for small marks, strong enough for the background they are on.
    func ticks(isDark: Bool) -> [Int] {
        switch self {
        case .winter: isDark ? [0xFF6A60, 0xFFD052, 0x5AD07C, 0x66B2FF] : [0xD93A30, 0xC98A00, 0x2A9A4C, 0x2B7FE0]
        case .spring: isDark ? [0xFF9DBF, 0x8FDC95] : [0xD9487E, 0x3C9A47]
        case .summer: isDark ? [0xFFC93C, 0xFF9A5C] : [0xC98A00, 0xE0662B]
        case .fall: isDark ? [0xF0813F, 0xF2B84A] : [0xC9502B, 0xB87A14]
        }
    }
}

extension Color {
    init(rgb: Int) { self.init(red: Double(rgb >> 16 & 255) / 255, green: Double(rgb >> 8 & 255) / 255, blue: Double(rgb & 255) / 255) }
}
