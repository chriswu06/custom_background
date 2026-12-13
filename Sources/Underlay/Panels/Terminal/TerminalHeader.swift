import SwiftUI

struct TerminalHeader: View {
    let tabs: TerminalTabs
    let overlay: OverlayState

    private static let widths = 72.0...180.0
    private static let spacing = 4.0

    var body: some View {
        PanelHeader(title: "Terminal", overlay: overlay) {
            HStack(spacing: 6) {
                tabBar
                Button { tabs.open() } label: { Image(systemName: "plus") }
                    .help("New Tab (⌘T)")
                    .accessibilityLabel("New Tab")
            }
            .layoutPriority(1)
        }
    }

    /// The tabs share the room evenly, and scroll once they would get too narrow.
    private var tabBar: some View {
        GeometryReader { geometry in
            let count = Double(max(tabs.all.count, 1))
            let width = min(max((geometry.size.width - (count - 1) * Self.spacing) / count, Self.widths.lowerBound), Self.widths.upperBound)
            ScrollViewReader { scroll in
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: Self.spacing) {
                        ForEach(tabs.all) { tab in
                            TerminalTabView(title: tabs.title(of: tab), isSelected: tab.id == tabs.list.selected,
                                            select: { tabs.select(tab) }, close: { tabs.close(tab) })
                                .frame(width: width)
                        }
                    }
                    .frame(minWidth: geometry.size.width, alignment: .trailing)
                }
                .onChange(of: tabs.list.selected) { _, id in scroll.scrollTo(id) }
            }
        }
        .frame(height: 24)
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
                .padding(.horizontal, 20)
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
