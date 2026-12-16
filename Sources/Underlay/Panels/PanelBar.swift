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
    /// What is at the right of the panel icons: the gap after the strip, the bell, the gear, the handle and the edge. Mold, when it is on, adds an icon.
    static let besideIcons = 6 + iconWidth * 2 + handleWidth + sidePadding - 4
    /// The room at the sides of a tab's content, the same as at the left of its title.
    static let contentInset: CGFloat = sidePadding + 4
    /// The widest a list gets, so that a row's name and its time stay close in a wide window.
    static let listWidth: CGFloat = 880
    /// The widest a block of text gets, so that a line is easy to follow.
    static let readingWidth: CGFloat = 680
    /// The widest a tab of cards side by side gets, such as Weather.
    static let boardWidth: CGFloat = 1120
    /// Mold's, kept as it was until its own design is done.
    static let columnWidth: CGFloat = 960
}

extension View {
    /// In the middle, and no wider than `width`. The room left in a wide window is the same at both sides, in every tab.
    func inColumn(_ width: CGFloat = PanelMetrics.listWidth) -> some View {
        frame(maxWidth: width, alignment: .leading).frame(maxWidth: .infinity)
    }
}

/// The top row of a panel: its title, then its controls at the right, next to the panel bar. Every tab's title is the same.
struct PanelHeader<Controls: View>: View {
    let title: String
    let overlay: OverlayState
    @ViewBuilder let controls: Controls

    var body: some View {
        HStack(spacing: 8) {
            // The controls give way first: a cut title like "Termi…" says nothing.
            Text(title).font(.panelTitle).displayTracking(20).lineLimit(1).layoutPriority(1)
            Spacer()
            controls
                .font(.system(size: 13))
                .foregroundStyle(.secondary)
                .opacity(overlay.isInteractive ? 1 : 0)
        }
        .buttonStyle(HeaderButtonStyle())
        .padding(.leading, PanelMetrics.contentInset)
        .padding(.trailing, overlay.barWidth + 8)
        .frame(height: PanelMetrics.headerHeight)
    }
}

/// The buttons in every tab's header, text or icon: 13 points, gray, and the text color under the pointer, whatever the tab around them
/// sets. The system's borderless style took the tab's color or the accent, so "Today" was white and "System Settings" blue.
struct HeaderButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View { Label(configuration: configuration) }

    private struct Label: View {
        let configuration: Configuration
        @Environment(\.isEnabled) private var isEnabled
        @State private var isPointedAt = false

        var body: some View {
            configuration.label
                .font(.system(size: 13))
                .foregroundStyle(isEnabled && (isPointedAt || configuration.isPressed) ? AnyShapeStyle(.primary) : AnyShapeStyle(.secondary))
                .opacity(isEnabled ? 1 : 0.4)
                .padding(.horizontal, 3)
                .frame(minHeight: 22)
                .contentShape(.rect)
                .onHover { isPointedAt = $0 }
        }
    }
}

extension PanelHeader where Controls == EmptyView {
    init(title: String, overlay: OverlayState) {
        self.init(title: title, overlay: overlay) { EmptyView() }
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
        .padding(.horizontal, PanelMetrics.contentInset)
        .padding(.vertical, 6)
        .background(.primary.opacity(0.08))
    }
}

/// The button for the tab wheel, the panel icons, then Mold, the bell, the gear and the handle that moves the window. The host draws it over every panel, in Front only.
struct PanelBar: View {
    let overlay: OverlayState
    let notices: NoticeFeed
    let favorites: TabFavorites
    let select: (PanelID) -> Void
    var openWheel: () -> Void = {}
    var openSettings: () -> Void = {}

    var body: some View {
        HStack(spacing: 0) {
            if overlay.panels.count(where: \.isInTabRow) > 1 {
                BarButton(symbol: "circle.grid.cross", label: "Tab wheel", action: openWheel)
                HStack(spacing: 0) {
                    ForEach(overlay.row.shown) { PanelTab(id: $0, isSelected: $0 == overlay.panel, badge: badge($0), favorites: favorites, select: select) }
                    if !overlay.row.more.isEmpty { MoreTabs(ids: overlay.row.more, badge: badge, select: select) }
                }
                .background(TabStrip())
                .padding(.trailing, 6)
            }
            if overlay.panels.contains(.mold) {
                BarButton(symbol: PanelID.mold.symbolName, label: PanelID.mold.title, isSelected: overlay.panel == .mold) { select(.mold) }
            }
            NoticeBell(feed: notices, overlay: overlay)
            BarButton(symbol: "gearshape", label: "Settings", action: openSettings)
            WindowDragHandle()
                .frame(width: PanelMetrics.handleWidth, height: PanelMetrics.tabHeight)
                .overlay(BarIcon(symbol: "line.3.horizontal").allowsHitTesting(false))
                .help("Drag to move")
        }
        .padding(.trailing, PanelMetrics.sidePadding - 4)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .trailing)
    }

    /// None in a work round of the focus timer.
    private func badge(_ id: PanelID) -> TabBadge { notices.center.isQuiet ? .none : overlay.badges[id] ?? .none }
}

/// An icon of the bar: every one is the same size and gray, and the tab on screen is the text color on a gray chip, so that the row is one
/// control and no tab is louder than another.
struct BarIcon: View {
    let symbol: String
    var isSelected = false
    var isPointedAt = false
    var height: CGFloat = PanelMetrics.tabHeight

    var body: some View {
        // The slide-out panel's icons are a little narrower than Front's.
        let width = height == PanelMetrics.tabHeight ? PanelMetrics.iconWidth : SlideOut.iconWidth
        Image(systemName: symbol)
            .font(.system(size: 13, weight: isSelected ? .semibold : .regular))
            .foregroundStyle(isSelected || isPointedAt ? AnyShapeStyle(.primary) : AnyShapeStyle(.secondary))
            .frame(width: width, height: height)
            .background {
                if isSelected || isPointedAt {
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(.primary.opacity(isSelected ? 0.12 : 0.06))
                        .padding(2)
                }
            }
            .contentShape(.rect)
    }
}

/// A tool of the bar that isn't a tab: the tab wheel, Mold, Settings.
struct BarButton: View {
    let symbol: String
    let label: String
    var isSelected = false
    var height: CGFloat = PanelMetrics.tabHeight
    let action: () -> Void
    @State private var isPointedAt = false

    var body: some View {
        Button(action: action) { BarIcon(symbol: symbol, isSelected: isSelected, isPointedAt: isPointedAt, height: height) }
            .buttonStyle(.plain)
            .onHover { isPointedAt = $0 }
            .help(label)
            .accessibilityLabel(label)
            .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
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
            BarIcon(symbol: "ellipsis")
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
            BarIcon(symbol: id.symbolName, isSelected: isSelected, isPointedAt: isPointedAt)
                .overlay(alignment: .topTrailing) { if let text = badge.text { BadgeLabel(text: text).allowsHitTesting(false) } }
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
private struct TabStrip: View {
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        RoundedRectangle(cornerRadius: 8, style: .continuous).fill(.primary.opacity(scheme == .dark ? 0.07 : 0.045))
    }
}
