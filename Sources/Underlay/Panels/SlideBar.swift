import AppKit
import SwiftUI
import UnderlayCore

/// The small row of tab icons at the top of the slide-out panel. All tabs are in it; past the width it scrolls.
struct SlideBar: View {
    let overlay: OverlayState
    let notices: NoticeFeed
    let select: (PanelID) -> Void
    var togglePin: () -> Void = {}

    static let height: CGFloat = 30

    var body: some View {
        HStack(spacing: 0) {
            tabs
            pin
        }
        .frame(height: Self.height)
    }

    /// Pinned, the panel stays while you work in another app.
    private var pin: some View {
        Button(action: togglePin) {
            Image(systemName: overlay.isSlidePinned ? "pin.fill" : "pin")
                .font(.system(size: 12))
                .rotationEffect(.degrees(overlay.isSlidePinned ? 0 : 45))
                .foregroundStyle(overlay.isSlidePinned ? AnyShapeStyle(Color.accentColor) : AnyShapeStyle(.secondary))
                .frame(width: 26, height: 24)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.trailing, PanelMetrics.sidePadding - 4)
        .help(overlay.isSlidePinned ? "Pinned: stays open while you work in other apps. Click to unpin." : "Pin, to keep it open while you work in other apps")
        .accessibilityLabel("Pin")
        .accessibilityValue(overlay.isSlidePinned ? "On" : "Off")
    }

    private var tabs: some View {
        ScrollViewReader { scroller in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 2) {
                    ForEach(ids) { id in SlideTab(id: id, isSelected: id == overlay.panel, badge: badge(id), select: select).id(id) }
                }
                .padding(.horizontal, PanelMetrics.sidePadding - 4)
            }
            .onAppear { scroller.scrollTo(overlay.panel) }
            .onChange(of: overlay.panel) { _, id in withAnimation(.smooth(duration: 0.2)) { scroller.scrollTo(id) } }
        }
        .frame(height: Self.height)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Tabs")
    }

    /// As in Front: the news is out of sight during a work round of the focus timer.
    private var ids: [PanelID] { overlay.isFocusing ? overlay.panels.filter { $0 != .news || $0 == overlay.panel } : overlay.panels }

    private func badge(_ id: PanelID) -> TabBadge { notices.center.isQuiet ? .none : overlay.badges[id] ?? .none }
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
                .frame(width: 26, height: 24)
                .background {
                    let chip = RoundedRectangle(cornerRadius: 6, style: .continuous)
                    if isSelected { chip.fill(id.tint.opacity(0.17)) } else if isPointedAt { chip.fill(.primary.opacity(0.07)) }
                }
                .overlay(alignment: .topTrailing) { if let text = badge.text { BadgeLabel(text: text).scaleEffect(0.85).allowsHitTesting(false) } }
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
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
