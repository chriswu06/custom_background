import SwiftUI

/// Underlay's type, the same in every tab: one family, SF Pro, in a few sizes. New York only for long text that is read, such as a
/// journal entry or a headline. Large figures, such as a time or a temperature, are SF Pro light with digits of one width, so that
/// they don't jump as they change. Nothing is smaller than 11 points: the glass behind it is never quite still.
///
/// | Style | Size | For |
/// |---|---|---|
/// | `panelTitle` | 20 semibold | The title at the top of a tab |
/// | `stateTitle` | 17 semibold | The line in the middle of an empty tab |
/// | `sectionTitle` | 15 semibold | A heading inside a tab, such as a news source or a day |
/// | `rowTitle` | 13 medium | The first line of a row in a list |
/// | body (system) | 13 | Text |
/// | `.callout` (system) | 12 | The second line of a row, and notes under a control |
/// | `meta` | 11 | Times, counts and other small print |
/// | `label` | 11 semibold | A small label over a group, such as a month or a column |
extension Font {
    static let panelTitle = Font.system(size: 20, weight: .semibold)
    static let sectionTitle = Font.system(size: 15, weight: .semibold)
    /// The line in the middle of an empty tab, or over a short message.
    static let stateTitle = Font.system(size: 17, weight: .semibold)
    static let rowTitle = Font.system(size: 13, weight: .medium)
    static let meta = Font.system(size: 11)
    static let label = Font.system(size: 11, weight: .semibold)

    /// A large figure: a time, a count or a temperature.
    static func numeral(_ size: CGFloat, weight: Font.Weight = .light, width: Font.Width = .standard) -> Font {
        .system(size: size, weight: weight).width(width).monospacedDigit()
    }

    /// Long text to read, in New York.
    static func reading(_ size: CGFloat = 15, weight: Font.Weight = .regular) -> Font { .system(size: size, weight: weight, design: .serif) }
}

extension Text {
    /// Large type set a little tighter, as the system does at display sizes.
    func displayTracking(_ size: CGFloat) -> Text { tracking(size >= 40 ? -size * 0.02 : size >= 20 ? -0.3 : 0) }
}
