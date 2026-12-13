import AppKit
import SwiftUI
import UnderlayCore

enum PanelMetrics {
    /// The top row of every panel, with the bar at its right end.
    static let headerHeight: CGFloat = 38
    static let sidePadding: CGFloat = 12
    static let iconWidth: CGFloat = 28
    static let handleWidth: CGFloat = 32
    /// What is at the right of the panel icons: the bell, the handle and the edge.
    static let besideIcons = iconWidth + handleWidth + sidePadding - 4
}

/// The top row of a panel: its title, then its controls at the right, next to the panel bar.
struct PanelHeader<Controls: View>: View {
    let title: String
    let overlay: OverlayState
    @ViewBuilder let controls: Controls

    var body: some View {
        HStack(spacing: 8) {
            Text(title).font(.title3.weight(.semibold)).lineLimit(1)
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
    init(title: String, overlay: OverlayState) {
        self.init(title: title, overlay: overlay) { EmptyView() }
    }
}

/// The panel icons, the bell and the handle that moves the window. The host draws it over every panel, in Front only.
struct PanelBar: View {
    let overlay: OverlayState
    let notices: NoticeFeed
    let select: (PanelID) -> Void

    var body: some View {
        HStack(spacing: 0) {
            if overlay.panels.count > 1 {
                ForEach(overlay.panels) { id in
                    Button { select(id) } label: {
                        Image(systemName: id.symbolName)
                            .foregroundStyle(id == overlay.panel ? Color.accentColor : .secondary)
                            .frame(width: PanelMetrics.iconWidth, height: 24)
                            .background(RoundedRectangle(cornerRadius: 6)
                                .fill(.primary.opacity(id == overlay.panel ? 0.12 : 0)))
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help(id.title)
                    .accessibilityLabel(id.title)
                    .accessibilityAddTraits(id == overlay.panel ? .isSelected : [])
                }
            }
            NoticeBell(feed: notices, overlay: overlay)
            WindowDragHandle()
                .frame(width: PanelMetrics.handleWidth, height: 24)
                .overlay(Image(systemName: "line.3.horizontal").foregroundStyle(.secondary).allowsHitTesting(false))
                .help("Drag to move")
        }
        .padding(.trailing, PanelMetrics.sidePadding - 4)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .trailing)
    }
}

/// Moves the borderless window when dragged.
private struct WindowDragHandle: NSViewRepresentable {
    final class HandleView: NSView {
        override func mouseDown(with event: NSEvent) { window?.performDrag(with: event) }
    }

    func makeNSView(context: Context) -> HandleView { HandleView() }
    func updateNSView(_ view: HandleView, context: Context) {}
}
