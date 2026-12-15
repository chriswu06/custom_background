import SwiftUI
import UnderlayCore

struct JournalView: View {
    let store: JournalStore
    let editor: JournalEditorLink
    let context: PanelContext

    @State private var isMonthOpen = false

    private var geometry: WeekGeometry { context.overlay.calendar?.geometry ?? AppSettings().geometry }

    var body: some View {
        VStack(spacing: 0) {
            PanelHeader(title: "Journal", overlay: context.overlay, design: .serif) { controls }
            GeometryReader { area in
                HStack(spacing: 0) {
                    JournalAgendaView(day: store.day, isToday: store.day == store.today, geometry: geometry, context: context)
                        .padding(.top, 6)
                        .frame(width: min(max(area.size.width * 0.28, 210), 320))
                    Divider().opacity(0.5)
                    entry
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var controls: some View {
        HStack(spacing: 2) {
            iconButton("Previous day", "chevron.left") { store.show(store.day.adding(days: -1)) }
            Button("Today") { store.show(store.today) }
                .disabled(store.day == store.today)
                .help("Go to today")
            iconButton("Next day", "chevron.right") { store.show(store.day.adding(days: 1)) }
            iconButton("Choose a day", "calendar.circle") { isMonthOpen.toggle() }
                .popover(isPresented: $isMonthOpen, arrowEdge: .bottom) {
                    JournalMonthView(store: store, geometry: geometry) { isMonthOpen = false }
                }
            iconButton("Show in Finder", "folder") { SharedJournal.showInFinder(store.placeInFinder(), context: context) }
        }
        .fixedSize()
        .padding(.trailing, 6)
    }

    private func iconButton(_ title: String, _ symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { Image(systemName: symbol).frame(width: 24, height: 22).contentShape(.rect) }
            .help(title)
            .accessibilityLabel(title)
    }

    private var entry: some View {
        VStack(spacing: 0) {
            ForEach(store.unsaved) { unsaved in
                JournalMessageBar(text: message(unsaved)) { Button("Try Again") { store.saveNow() } }
            }
            if let notice = store.notice {
                JournalMessageBar(text: notice.message) {
                    Button { store.dismissNotice() } label: { Image(systemName: "xmark") }
                        .buttonStyle(.borderless)
                        .help("Dismiss")
                        .accessibilityLabel("Dismiss")
                }
            }
            if let blocked = store.blocked {
                Text(blocked)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .padding(24)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                JournalEditor(store: store, revision: store.revision, link: editor,
                              label: "Entry for \(date(store.day))",
                              prompt: store.day == store.today ? "How was today? Start anywhere." : "What happened this day?")
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func date(_ day: JournalDay) -> String {
        day.start(in: geometry.calendar).formatted(geometry.dateStyle.month(.wide).day())
    }

    private func message(_ unsaved: UnsavedEntry) -> String {
        let what = unsaved.day == store.day ? "This entry" : "The entry for \(date(unsaved.day))"
        return "\(what) isn't saved yet: \(unsaved.reason). Your text is kept here, and Underlay keeps trying."
    }
}

/// Something to know about, above the entry.
private struct JournalMessageBar<Action: View>: View {
    let text: String
    @ViewBuilder let action: Action

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.yellow).accessibilityHidden(true)
            Text(text).font(.callout).fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
            Spacer(minLength: 8)
            action
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 6)
        .background(.yellow.opacity(0.12))
    }
}
