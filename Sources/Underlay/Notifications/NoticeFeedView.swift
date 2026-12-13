import SwiftUI
import UnderlayCore

/// The feed, and where its buttons lead.
@MainActor
struct NoticeFeed {
    let center: NoticeCenter
    let open: (Notice.Target) -> Void
    let openSettings: () -> Void
}

/// Opens the feed, and counts what is new in it.
struct NoticeBell: View {
    let feed: NoticeFeed
    let overlay: OverlayState
    @State private var isOpen = false

    var body: some View {
        let count = isOpen ? 0 : feed.center.newCount
        Button { isOpen.toggle() } label: {
            Image(systemName: count > 0 ? "bell.fill" : "bell")
                .foregroundStyle(.secondary)
                .frame(width: PanelMetrics.iconWidth, height: 24)
                .overlay(alignment: .topTrailing) {
                    if count > 0 {
                        Text(count > 99 ? "99+" : "\(count)")
                            .font(.system(size: 9, weight: .bold)).monospacedDigit()
                            .foregroundStyle(.white)
                            .padding(.horizontal, 3.5)
                            .frame(minWidth: 14, minHeight: 14)
                            .background(.red, in: .capsule)
                            .fixedSize()
                    }
                }
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .help("Notifications")
        .accessibilityLabel(count > 0 ? "Notifications, \(count) new" : "Notifications")
        .popover(isPresented: $isOpen, arrowEdge: .bottom) {
            NoticeFeedView(feed: feed, geometry: overlay.calendar?.geometry ?? AppSettings().geometry) { isOpen = false }
        }
        .onChange(of: isOpen) {
            // Not before it closes, so that the new ones are marked while it is open.
            if !isOpen { feed.center.markSeen() }
        }
    }
}

private struct NoticeFeedView: View {
    let feed: NoticeFeed
    let geometry: WeekGeometry
    let close: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Text("Notifications").font(.headline)
                Spacer()
                if !feed.center.entries.isEmpty { Button("Clear All", action: feed.center.clear) }
                Button {
                    close()
                    feed.openSettings()
                } label: { Image(systemName: "gearshape") }
                    .help("Notification settings")
                    .accessibilityLabel("Notification settings")
            }
            .buttonStyle(.borderless)
            .padding(12)
            Divider()
            if feed.center.entries.isEmpty {
                Text("Nothing to see yet").foregroundStyle(.secondary).frame(maxWidth: .infinity, minHeight: 88)
            } else {
                ScrollView {
                    VStack(spacing: 2) {
                        ForEach(feed.center.entries) { notice in
                            NoticeRow(notice: notice, isNew: feed.center.isNew(notice.id), time: time(notice.date)) {
                                close()
                                feed.open(notice.target)
                            } remove: {
                                feed.center.remove(notice.id)
                            }
                        }
                    }
                    .padding(6)
                }
                .frame(maxHeight: 380)
                .fixedSize(horizontal: false, vertical: true) // as high as its entries, up to that
            }
        }
        .frame(width: 340)
    }

    private func time(_ date: Date) -> String {
        let style = geometry.calendar.isDateInToday(date) ? geometry.dateStyle : geometry.dateStyle.month().day()
        return date.formatted(style.hour().minute())
    }
}

private struct NoticeRow: View {
    let notice: Notice
    let isNew: Bool
    let time: String
    let open: () -> Void
    let remove: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: open) {
            HStack(alignment: .top, spacing: 9) {
                Image(systemName: notice.kind.panel.symbolName).foregroundStyle(isNew ? Color.accentColor : .secondary)
                    .frame(width: 20).padding(.top, 1)
                VStack(alignment: .leading, spacing: 2) {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text(notice.title).fontWeight(isNew ? .semibold : .regular).lineLimit(1)
                        Spacer(minLength: 4)
                        // The button to remove it takes this place.
                        Text(time).font(.caption).foregroundStyle(.secondary).opacity(isHovered ? 0 : 1)
                    }
                    if !notice.body.isEmpty { Text(notice.body).font(.callout).foregroundStyle(.secondary).lineLimit(1) }
                }
            }
            .padding(8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.primary.opacity(isHovered ? 0.07 : 0), in: .rect(cornerRadius: 7))
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .help([notice.title, notice.body].filter { !$0.isEmpty }.joined(separator: "\n"))
        .accessibilityElement(children: .combine)
        .accessibilityAction(named: "Remove", remove)
        .overlay(alignment: .topTrailing) {
            if isHovered {
                Button(action: remove) {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary).frame(width: 22, height: 22).contentShape(.rect)
                }
                .buttonStyle(.plain)
                .help("Remove")
                .accessibilityHidden(true)
                .padding(5)
            }
        }
        .onHover { isHovered = $0 }
    }
}
