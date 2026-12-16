import AppKit
import SwiftUI
import UnderlayCore

/// The icons at the top of the slide-out panel: every tab that Front has, in the same order, on as many rows as they take, and at the
/// right of the first row the tab wheel, the bell and Settings, as in Front, and the pin.
struct SlideBar: View {
    let overlay: OverlayState
    let notices: NoticeFeed
    let select: (PanelID) -> Void
    var togglePin: () -> Void = {}
    var openWheel: () -> Void = {}
    var openSettings: () -> Void = {}

    var body: some View {
        GeometryReader { space in
            HStack(alignment: .top, spacing: 0) {
                let columns = Array(repeating: GridItem(.fixed(SlideOut.iconWidth), spacing: SlideOut.spacing, alignment: .leading),
                                    count: SlideOut.columns(width: space.size.width))
                LazyVGrid(columns: columns, alignment: .leading, spacing: 0) {
                    ForEach(ids) { id in SlideTab(id: id, isSelected: id == overlay.panel, badge: badge(id), select: select) }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                HStack(spacing: 0) {
                    tool("circle.grid.cross", "Tab wheel", action: openWheel)
                    NoticeBell(feed: notices, overlay: overlay)
                        .frame(width: SlideOut.iconWidth, height: SlideOut.rowHeight)
                    tool("gearshape", "Settings", action: openSettings)
                    pin
                }
            }
            .padding(.horizontal, SlideOut.edge)
            .padding(.top, 2)
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Tabs")
    }

    /// Front's list: the news is out of sight during a work round of the focus timer, unless it is on screen.
    private var ids: [PanelID] { overlay.isFocusing ? overlay.panels.filter { $0 != .news || $0 == overlay.panel } : overlay.panels }

    private func badge(_ id: PanelID) -> TabBadge { notices.center.isQuiet ? .none : overlay.badges[id] ?? .none }

    private func tool(_ symbol: String, _ label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
                .frame(width: SlideOut.iconWidth, height: SlideOut.rowHeight)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(label)
        .accessibilityLabel(label)
    }

    /// Pinned, the panel stays while you work in another app.
    private var pin: some View {
        Button(action: togglePin) {
            Image(systemName: overlay.isSlidePinned ? "pin.fill" : "pin")
                .font(.system(size: 12))
                .rotationEffect(.degrees(overlay.isSlidePinned ? 0 : 45))
                .foregroundStyle(overlay.isSlidePinned ? AnyShapeStyle(Color.accentColor) : AnyShapeStyle(.secondary))
                .frame(width: SlideOut.iconWidth, height: SlideOut.rowHeight)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(overlay.isSlidePinned ? "Pinned: stays open while you work in other apps. Click to unpin." : "Pin, to keep it open while you work in other apps")
        .accessibilityLabel("Pin")
        .accessibilityValue(overlay.isSlidePinned ? "On" : "Off")
    }
}

private struct SlideTab: View {
    let id: PanelID
    let isSelected: Bool
    let badge: TabBadge
    let select: (PanelID) -> Void
    @State private var isPointedAt = false

    var body: some View {
        Button { select(id) } label: {
            Image(systemName: id.symbolName)
                .font(.system(size: 12))
                .symbolVariant(isSelected ? .fill : .none)
                .fontWeight(isSelected ? .semibold : .regular)
                .foregroundStyle(isSelected ? AnyShapeStyle(id.tint) : AnyShapeStyle(.primary.opacity(isPointedAt ? 0.9 : 0.6)))
                .frame(width: SlideOut.iconWidth, height: SlideOut.rowHeight - 2)
                .background {
                    let chip = RoundedRectangle(cornerRadius: 6, style: .continuous)
                    if isSelected { chip.fill(id.tint.opacity(0.17)) } else if isPointedAt { chip.fill(.primary.opacity(0.07)) }
                }
                .overlay(alignment: .topTrailing) { if let text = badge.text { BadgeLabel(text: text).scaleEffect(0.85).allowsHitTesting(false) } }
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .frame(height: SlideOut.rowHeight)
        .onHover { isPointedAt = $0 }
        .help(id.title)
        .accessibilityLabel(badge.text.map { "\(id.title), \($0.isEmpty ? "something" : $0) unread" } ?? id.title)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

/// The slide-out panel takes the keyboard without making Underlay the active app, and AppKit may keep a click on a window of an app
/// that isn't active for itself. Its tab icons and pin take that click.
final class FirstClickHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}
