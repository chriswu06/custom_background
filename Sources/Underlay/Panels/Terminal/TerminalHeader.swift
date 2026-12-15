import SwiftUI

struct TerminalHeader: View {
    let tabs: TerminalTabs
    let overlay: OverlayState

    private static let widths = 88.0...180.0
    private static let spacing = 4.0
    /// What the title (20-point bold since 2026-12-14) and the button for a new tab take, with the space around them.
    private static let others = 200.0

    var body: some View {
        GeometryReader { geometry in
            PanelHeader(title: "Terminal", overlay: overlay) {
                tabBar(width: max(geometry.size.width - overlay.barWidth - Self.others, Self.widths.lowerBound))
                Button { tabs.open() } label: { Image(systemName: "plus") }
                    .help("New Tab (⌘T)")
                    .accessibilityLabel("New Tab")
            }
        }
    }

    /// The tabs share the room evenly, and scroll once they would get too narrow.
    private func tabBar(width total: Double) -> some View {
        let count = Double(max(tabs.all.count, 1))
        let width = min(max((total - (count - 1) * Self.spacing) / count, Self.widths.lowerBound), Self.widths.upperBound)
        return ScrollViewReader { scroll in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: Self.spacing) {
                    ForEach(tabs.all) { tab in
                        TerminalTabView(title: tabs.title(of: tab), isSelected: tab.id == tabs.list.selected,
                                        select: { tabs.select(tab) }, close: { tabs.close(tab) })
                            .frame(width: width)
                    }
                }
                .frame(minWidth: total, alignment: .trailing)
            }
            // A new tab is there to scroll to only after this update.
            .onChange(of: tabs.list) { _, list in
                guard let id = list.selected else { return }
                Task { scroll.scrollTo(id) }
            }
        }
        .frame(width: total, height: 24)
    }
}

private struct TerminalTabView: View {
    let title: String
    let isSelected: Bool
    let select: () -> Void
    let close: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: select) {
            Text(title)
                .font(.callout)
                .lineLimit(1)
                .truncationMode(.middle)
                .foregroundStyle(isSelected ? .primary : .secondary)
                .padding(.leading, 20)
                .padding(.trailing, 8)
                .frame(maxWidth: .infinity, minHeight: 24)
                .background(RoundedRectangle(cornerRadius: 6).fill(.primary.opacity(isSelected ? 0.12 : isHovered ? 0.06 : 0)))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(title)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .overlay(alignment: .leading) {
            Button(action: close) {
                Image(systemName: "xmark").font(.system(size: 9, weight: .semibold)).frame(width: 20, height: 24).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)
            .opacity(isSelected || isHovered ? 1 : 0)
            .help("Close Tab (⌘W)")
            .accessibilityLabel("Close \(title)")
        }
        .onHover { isHovered = $0 }
    }
}
