import AppKit
import SwiftUI
import UnderlayCore

enum PanelMetrics {
    /// The top row of every panel, with the bar at its right end.
    static let headerHeight: CGFloat = 38
    static let sidePadding: CGFloat = 12
    static let iconWidth: CGFloat = 28
    static let tabHeight: CGFloat = 26
    static let handleWidth: CGFloat = 32
    /// What a panel's title and controls need at the left of the bar.
    static let headerRoom: CGFloat = 390
    /// What is at the right of the panel icons: the bell, the gear, the handle and the edge.
    static let besideIcons = iconWidth * 2 + handleWidth + sidePadding - 4
    /// Where lists end in a wide window, so that what belongs together stays close.
    static let columnWidth: CGFloat = 960
}

extension View {
    /// In the middle, and no wider than a list should be.
    func inColumn() -> some View { frame(maxWidth: PanelMetrics.columnWidth).frame(maxWidth: .infinity) }
}

/// The top row of a panel: its title, then its controls at the right, next to the panel bar.
struct PanelHeader<Controls: View>: View {
    let title: String
    let overlay: OverlayState
    /// Serif for the tabs that are for reading and writing, like the journal and the news.
    var design: Font.Design = .rounded
    @ViewBuilder let controls: Controls

    var body: some View {
        HStack(spacing: 8) {
            // The controls give way first: a cut title like "Termi…" says nothing.
            Text(title).font(.system(size: design == .serif ? 21 : 20, weight: .bold, design: design)).lineLimit(1).layoutPriority(1)
            Spacer()
            controls.opacity(overlay.isInteractive ? 1 : 0)
        }
        .buttonStyle(.borderless)
        .padding(.leading, PanelMetrics.sidePadding + 4)
        .padding(.trailing, overlay.barWidth + 8)
        .frame(height: PanelMetrics.headerHeight)
    }
}

extension PanelHeader where Controls == EmptyView {
    init(title: String, overlay: OverlayState, design: Font.Design = .rounded) {
        self.init(title: title, overlay: overlay, design: design) { EmptyView() }
    }
}

/// Something to know, below the header, until it is dismissed.
struct PanelNoticeRow: View {
    let text: String
    let dismiss: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "info.circle").foregroundStyle(.secondary)
            Text(text).font(.callout).lineLimit(3).help(text)
            Spacer(minLength: 8)
            Button(action: dismiss) { Image(systemName: "xmark") }
                .buttonStyle(.borderless)
                .help("Dismiss")
                .accessibilityLabel("Dismiss")
        }
        .padding(.horizontal, PanelMetrics.sidePadding + 4)
        .padding(.vertical, 6)
        .background(.primary.opacity(0.08))
    }
}

/// The button for the tab wheel, the panel icons, the bell, the gear and the handle that moves the window. The host draws it over every panel, in Front only.
struct PanelBar: View {
    let overlay: OverlayState
    let notices: NoticeFeed
    let favorites: TabFavorites
    let select: (PanelID) -> Void
    var openWheel: () -> Void = {}
    var openSettings: () -> Void = {}

    var body: some View {
        HStack(spacing: 0) {
            if overlay.panels.count > 1 {
                Button(action: openWheel) {
                    Image(systemName: "circle.grid.cross")
                        .foregroundStyle(.secondary)
                        .frame(width: PanelMetrics.iconWidth, height: PanelMetrics.tabHeight)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("Tab wheel")
                .accessibilityLabel("Tab wheel")
                HStack(spacing: 0) {
                    ForEach(overlay.row.shown) { PanelTab(id: $0, isSelected: $0 == overlay.panel, badge: badge($0), favorites: favorites, select: select) }
                    if !overlay.row.more.isEmpty { MoreTabs(ids: overlay.row.more, badge: badge, select: select) }
                }
                .background(TabGlass())
            }
            NoticeBell(feed: notices, overlay: overlay)
            Button(action: openSettings) {
                Image(systemName: "gearshape")
                    .foregroundStyle(.secondary)
                    .frame(width: PanelMetrics.iconWidth, height: 24)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .help("Settings")
            .accessibilityLabel("Settings")
            WindowDragHandle()
                .frame(width: PanelMetrics.handleWidth, height: 24)
                .overlay(Image(systemName: "line.3.horizontal").foregroundStyle(.secondary).allowsHitTesting(false))
                .help("Drag to move")
        }
        .padding(.trailing, PanelMetrics.sidePadding - 4)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .trailing)
    }

    /// None in a work round of the focus timer.
    private func badge(_ id: PanelID) -> TabBadge { notices.center.isQuiet ? .none : overlay.badges[id] ?? .none }
}

/// The tabs that have no room in the row.
private struct MoreTabs: View {
    let ids: [PanelID]
    let badge: (PanelID) -> TabBadge
    let select: (PanelID) -> Void

    var body: some View {
        let hasNews = ids.contains { badge($0).text != nil }
        Menu {
            ForEach(ids) { id in
                let text = badge(id).text
                Button { select(id) } label: { Label(text.map { $0.isEmpty ? "\(id.title) •" : "\(id.title) (\($0))" } ?? id.title, systemImage: id.symbolName) }
            }
        } label: {
            Image(systemName: "ellipsis")
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .frame(width: PanelMetrics.iconWidth, height: PanelMetrics.tabHeight)
        .overlay(alignment: .topTrailing) { if hasNews { BadgeLabel(text: "").allowsHitTesting(false) } }
        .help("More tabs")
        .accessibilityLabel(hasNews ? "More tabs, something unread" : "More tabs")
    }
}

private struct PanelTab: View {
    let id: PanelID
    let isSelected: Bool
    let badge: TabBadge
    let favorites: TabFavorites
    let select: (PanelID) -> Void
    @State private var isPointedAt = false

    var body: some View {
        Button { select(id) } label: {
            // The chosen tab as the system draws one: filled, in its own color, on a flat chip of that color.
            Image(systemName: id.symbolName)
                .symbolVariant(isSelected ? .fill : .none)
                .fontWeight(isSelected ? .semibold : .regular)
                .foregroundStyle(isSelected ? AnyShapeStyle(id.tint) : AnyShapeStyle(.primary.opacity(isPointedAt ? 0.9 : 0.62)))
                .frame(width: PanelMetrics.iconWidth, height: PanelMetrics.tabHeight)
                .background {
                    let chip = RoundedRectangle(cornerRadius: 6, style: .continuous)
                    if isSelected {
                        chip.fill(id.tint.opacity(0.17)).padding(1.5)
                    } else if isPointedAt {
                        chip.fill(.primary.opacity(0.07)).padding(1.5)
                    }
                }
                .overlay(alignment: .topTrailing) { if let text = badge.text { BadgeLabel(text: text).allowsHitTesting(false) } }
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { isPointedAt = $0 }
        .contextMenu { WheelMenuItems(id: id, favorites: favorites) }
        .help(id.title)
        .accessibilityLabel(badge.text.map { "\(id.title), \($0.isEmpty ? "something" : $0) unread" } ?? id.title)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

/// A number, or with an empty text only a dot, at the corner of an icon.
struct BadgeLabel: View {
    let text: String

    var body: some View {
        if text.isEmpty {
            Circle().fill(.red).frame(width: 7, height: 7).padding(3)
        } else {
            Text(text)
                .font(.system(size: 9, weight: .bold)).monospacedDigit()
                .foregroundStyle(.white)
                .padding(.horizontal, 3.5)
                .frame(minWidth: 14, minHeight: 14)
                .background(.red, in: .capsule)
                .fixedSize()
        }
    }
}

/// Moves its window when dragged.
struct WindowDragHandle: NSViewRepresentable {
    final class HandleView: NSView {
        override func mouseDown(with event: NSEvent) { window?.performDrag(with: event) }
    }

    func makeNSView(context: Context) -> HandleView { HandleView() }
    func updateNSView(_ view: HandleView, context: Context) {}
}

/// The bar of tabs: a flat strip, a shade off the header, so that the row reads as one control.
private struct TabGlass: View {
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        RoundedRectangle(cornerRadius: 8, style: .continuous).fill(.primary.opacity(scheme == .dark ? 0.07 : 0.045))
    }
}
