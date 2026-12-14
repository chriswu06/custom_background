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
