import AppKit

extension NSColor {
    /// Black or white, let through by `alpha`. For text views on the overlay's blur: the system's secondary
    /// colors are made for being blended into it, which text views don't do, and come out far too dark.
    static func soft(_ alpha: CGFloat) -> NSColor {
        NSColor(name: nil) { appearance in
            let isDark = appearance.bestMatch(from: [.aqua, .darkAqua, .vibrantLight, .vibrantDark])
                .map { $0 == .darkAqua || $0 == .vibrantDark } ?? false
            return (isDark ? NSColor.white : .black).withAlphaComponent(alpha)
        }
    }
}
