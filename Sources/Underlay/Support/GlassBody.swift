import SwiftUI

/// A piece of glass that lies on a panel, in the light of `tint`.
struct GlassBody: View {
    let radius: CGFloat
    let tint: Color
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: radius), isDark = scheme == .dark
        shape
            .fill(LinearGradient(colors: isDark ? [.white.opacity(0.16), .white.opacity(0.06)] : [.white.opacity(0.85), .white.opacity(0.5)],
                                 startPoint: .top, endPoint: .bottom))
            .overlay { shape.fill(tint.opacity(isDark ? 0.22 : 0.1)) }
            .overlay {
                shape.strokeBorder(LinearGradient(colors: isDark ? [.white.opacity(0.42), .white.opacity(0.08)] : [.white, .black.opacity(0.14)],
                                                  startPoint: .top, endPoint: .bottom))
            }
            .shadow(color: .black.opacity(isDark ? 0.35 : 0.16), radius: 18, y: 8)
    }
}

/// A quieter piece of glass for cards, rows and fields: lit from above, with a thin rim and a soft shadow.
struct GlassCard: View {
    let radius: CGFloat
    var tint: Color = .clear
    var isRaised = true
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous), isDark = scheme == .dark
        shape
            .fill(LinearGradient(colors: isDark ? [.white.opacity(0.13), .white.opacity(0.05)] : [.white.opacity(0.72), .white.opacity(0.42)],
                                 startPoint: .top, endPoint: .bottom))
            .overlay { shape.fill(tint.opacity(isDark ? 0.16 : 0.08)) }
            .overlay {
                shape.strokeBorder(LinearGradient(colors: isDark ? [.white.opacity(0.3), .white.opacity(0.06)] : [.white.opacity(0.95), .black.opacity(0.08)],
                                                  startPoint: .top, endPoint: .bottom), lineWidth: 1)
            }
            .shadow(color: .black.opacity(isRaised ? (isDark ? 0.22 : 0.08) : 0), radius: 8, y: 3)
    }
}

extension View {
    /// Lays the view on a `GlassCard`.
    func glassCard(_ radius: CGFloat, tint: Color = .clear, isRaised: Bool = true) -> some View {
        background { GlassCard(radius: radius, tint: tint, isRaised: isRaised) }
    }
}
