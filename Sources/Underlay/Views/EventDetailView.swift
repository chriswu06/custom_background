import AppKit
import SwiftUI
import UnderlayCore

struct EventDetailView: View {
    let event: CalendarEvent
    let store: CalendarStore
    let onEdit: (CalendarEvent) -> Void
    let close: () -> Void
    @Environment(LeaveByModel.self) private var leaveBy: LeaveByModel?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(event.displayTitle).font(.title3.weight(.semibold))
                .fixedSize(horizontal: false, vertical: true)
            Text(event.timeLabel(geometry: store.geometry))
                .foregroundStyle(.secondary)
            if let calendar = store.calendar(for: event) {
                HStack(spacing: 6) {
                    Circle().fill(Color(hex: store.colorHex(for: event))).frame(width: 9, height: 9)
                    Text(calendar.displayName)
                }
            }
            if let location = event.location, !location.isEmpty {
                Label { Text(linkified(location)) } icon: { Image(systemName: "mappin.and.ellipse") }
                if let leaveBy { LeaveByRow(event: event, model: leaveBy, geometry: store.geometry, close: close) }
            }
            if let url = event.meetURL {
                Button { NSWorkspace.shared.open(url) } label: {
                    Label("Join Google Meet", systemImage: "video.fill")
                }
                .buttonStyle(.borderedProminent)
            }
            if let description = event.description, !description.isEmpty {
                let text = Text(linkified(plainDescription(description))).textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                ViewThatFits(in: .vertical) {
                    text
                    ScrollView { text }
                }
                .frame(maxHeight: 160)
            }
            if !event.otherGuests.isEmpty { guests }
            if event.selfAttendee != nil { rsvp }
            Divider()
            actions
        }
        .padding(16)
        .frame(width: 320, alignment: .leading)
    }

    private var guests: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("^[\(event.otherGuests.count) guest](inflect: true)").font(.caption).foregroundStyle(.secondary)
            ForEach(event.otherGuests, id: \.email) { guest in
                let status = Self.status(of: guest)
                HStack(spacing: 6) {
                    Image(systemName: status.icon).foregroundStyle(status.color).frame(width: 16)
                        .accessibilityLabel(status.label)
                    Text(guest.displayName ?? guest.email).lineLimit(1)
                }
                .help(status.label)
            }
        }
    }

    private static func status(of guest: Attendee) -> (icon: String, color: Color, label: String) {
        switch guest.responseStatus {
        case .accepted: ("checkmark", .green, "Accepted")
        case .declined: ("xmark", .red, "Declined")
        case .tentative: ("questionmark", .orange, "Maybe")
        case .needsAction, nil: ("ellipsis", .secondary, "Awaiting response")
        }
    }

    private var rsvp: some View {
        HStack(spacing: 6) {
            Text("Going?")
            Spacer()
            rsvpButton("Yes", .accepted)
            rsvpButton("No", .declined)
            rsvpButton("Maybe", .tentative)
        }
    }

    @ViewBuilder private func rsvpButton(_ title: String, _ status: ResponseStatus) -> some View {
        let button = Button(title) { Task { await store.respond(to: event, with: status) } }
        if event.myResponse == status {
            button.buttonStyle(.borderedProminent).accessibilityAddTraits(.isSelected)
        } else {
            button.buttonStyle(.bordered)
        }
    }

    private var actions: some View {
        HStack {
            Button("Edit") {
                close()
                onEdit(event)
            }
            Spacer()
            Button("Delete", role: .destructive) { delete() }
        }
        .disabled(!store.canEdit(event))
    }

    private func delete() {
        close()
        var scope = RecurrenceScope.thisEvent
        if event.recurringEventId != nil {
            guard let choice = Prompts.recurrenceScope(title: "Delete recurring event") else { return }
            scope = choice
        }
        var sendUpdates = SendUpdates.none
        if event.isOrganizer, !event.otherGuests.isEmpty {
            guard let choice = Prompts.sendUpdates(title: "Send cancellation emails to guests?") else { return }
            sendUpdates = choice
        }
        Task { await store.delete(event, scope: scope, sendUpdates: sendUpdates) }
    }
}

/// Text with its web and mail addresses as links. Others, which could start a program, stay text.
func linkified(_ string: String) -> AttributedString {
    var result = AttributedString(string)
    guard let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue) else {
        return result
    }
    for match in detector.matches(in: string, range: NSRange(string.startIndex..., in: string)) {
        guard let url = match.url, url.isSafeLink, let range = Range(match.range, in: result) else { continue }
        result[range].link = url
    }
    return result
}

extension View {
    /// Shows the event's details in a popover anchored to this view while `openBlock` is `id`.
    func detailPopover(id: String, openBlock: Binding<String?>, event: CalendarEvent, store: CalendarStore,
                       onEdit: @escaping (CalendarEvent) -> Void) -> some View {
        blockPopover(id: id, openBlock: openBlock) { close in
            EventDetailView(event: event, store: store, onEdit: onEdit, close: close)
        }
    }

    /// Shows `detail` in a popover anchored to this view while `openBlock` is `id`. It is given a way to close itself.
    func blockPopover(id: String, openBlock: Binding<String?>,
                      @ViewBuilder detail: @escaping (_ close: @escaping () -> Void) -> some View) -> some View {
        modifier(BlockPopover(id: id, openBlock: openBlock, detail: detail))
    }
}

@MainActor
enum PopoverClosing {
    fileprivate static var last = Date.distantPast
    /// True right after a popover closes, which is when the click that closed it arrives elsewhere.
    static var wasJustNow: Bool { Date().timeIntervalSince(last) < 0.4 }
}

private struct BlockPopover<Detail: View>: ViewModifier {
    let id: String
    @Binding var openBlock: String?
    let detail: (_ close: @escaping () -> Void) -> Detail

    func body(content: Content) -> some View {
        let isPresented = Binding(get: { openBlock == id },
                                  set: { if $0 { openBlock = id } else if openBlock == id { openBlock = nil } })
        content
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { openBlock = id }
            .onChange(of: isPresented.wrappedValue) { _, isOpen in if !isOpen { PopoverClosing.last = Date() } }
            .popover(isPresented: isPresented) { detail { isPresented.wrappedValue = false } }
    }
}
