import SwiftUI
import UnderlayCore

/// A dial with hands, drawn for the Clock tab: the large one for here, small ones for the cities, dark while it is night there.
struct ClockDial: View {
    let date: Date
    let zone: TimeZone
    var showsSeconds = false
    /// Small dials are shaded by the time of day; the large one is open glass.
    var night: Bool?

    var body: some View {
        Canvas { context, size in
            let radius = min(size.width, size.height) / 2, center = CGPoint(x: size.width / 2, y: size.height / 2)
            let isSmall = radius < 40
            let ink: Color = switch night { case true?: .white; case false?: Color(white: 0.12); case nil: .primary }
            let face = Path(ellipseIn: CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2).insetBy(dx: 0.5, dy: 0.5))
            switch night {
            case true?: context.fill(face, with: .color(Color(red: 0.12, green: 0.16, blue: 0.3)))
            case false?: context.fill(face, with: .color(Color(red: 1, green: 0.97, blue: 0.9)))
            case nil: context.fill(face, with: .color(.primary.opacity(0.035)))
            }
            context.stroke(face, with: .color((night == nil ? Color.primary : .black).opacity(isSmall ? 0.2 : 0.16)), lineWidth: 1)

            func point(_ fraction: Double, _ distance: CGFloat) -> CGPoint {
                let angle = fraction * 2 * .pi - .pi / 2
                return CGPoint(x: center.x + cos(angle) * distance, y: center.y + sin(angle) * distance)
            }
            func line(_ fraction: Double, from start: CGFloat, to end: CGFloat, width: CGFloat, _ color: Color) {
                var path = Path()
                path.move(to: point(fraction, start))
                path.addLine(to: point(fraction, end))
                context.stroke(path, with: .color(color), style: StrokeStyle(lineWidth: width, lineCap: .round))
            }

            // The marks: every minute on the large dial, the hours on both.
            for mark in 0..<60 where !isSmall || mark.isMultiple(of: 5) {
                let isHour = mark.isMultiple(of: 5), isQuarter = mark.isMultiple(of: 15)
                let length = radius * (isSmall ? 0.14 : isQuarter ? 0.12 : isHour ? 0.085 : 0.035)
                line(Double(mark) / 60, from: radius * 0.92 - length, to: radius * 0.92,
                     width: isSmall ? 1 : isHour ? max(radius * 0.018, 1.5) : 1,
                     ink.opacity(isHour ? (isSmall ? 0.5 : 0.8) : 0.3))
            }

            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = zone
            let parts = calendar.dateComponents([.hour, .minute, .second], from: date)
            let seconds = Double(parts.second ?? 0), minutes = Double(parts.minute ?? 0) + seconds / 60
            let hours = Double((parts.hour ?? 0) % 12) + minutes / 60
            line(hours / 12, from: -radius * 0.08, to: radius * 0.5, width: max(radius * (isSmall ? 0.1 : 0.045), 2), ink)
            line(minutes / 60, from: -radius * 0.08, to: radius * 0.76, width: max(radius * (isSmall ? 0.07 : 0.028), 1.5), ink)
            if showsSeconds {
                line(seconds / 60, from: -radius * 0.16, to: radius * 0.84, width: max(radius * 0.009, 1), PanelID.clock.tint)
            }
            let cap = radius * (isSmall ? 0.1 : 0.04)
            context.fill(Path(ellipseIn: CGRect(x: center.x - cap, y: center.y - cap, width: cap * 2, height: cap * 2)),
                         with: .color(showsSeconds ? PanelID.clock.tint : ink))
        }
        .aspectRatio(1, contentMode: .fit)
    }
}
