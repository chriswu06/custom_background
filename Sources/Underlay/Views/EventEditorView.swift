import SwiftUI
import UnderlayCore

struct EventEditorView: View {
    @State var draft: EventDraft
    /// Nil when creating.
    let original: CalendarEvent?
    let store: CalendarStore
    /// Called as soon as there is something to lose by closing the editor.
    let onEdited: () -> Void
    let close: () -> Void

    @FocusState private var isTitleFocused: Bool
    @State private var guestText = ""
    @State private var error: String?
    private var calendar: Calendar { store.geometry.calendar }

    var body: some View {
        VStack(spacing: 0) {
            Form {
                TextField("Title", text: $draft.title, prompt: Text("Add title")).focused($isTitleFocused)
                calendarPicker
                Toggle("All day", isOn: Binding(get: { draft.isAllDay },
                                                set: { draft.setAllDay($0, calendar: calendar) }))
                DatePicker("Starts", selection: Binding(get: { draft.start },
                                                        set: { draft.moveStart(to: $0, calendar: calendar) }),
                           displayedComponents: dateComponents)
                DatePicker("Ends", selection: $draft.end, displayedComponents: dateComponents)
                repeatRow
                TextField("Location", text: $draft.location, prompt: Text("Add location"))
                guestRows
                Toggle("Add Google Meet video conferencing", isOn: $draft.addMeet)
                LabeledContent("Description") {
                    TextEditor(text: $draft.notes)
                        .font(.body)
                        .scrollContentBackground(.hidden)
                        .padding(4)
                        .frame(height: 80)
                        .background(.quaternary.opacity(0.5), in: .rect(cornerRadius: 6))
                }
            }
            .formStyle(.grouped)
            Divider()
            HStack {
                if let error { Text(error).foregroundStyle(.red).font(.callout) }
                Spacer()
                Button("Cancel", action: close).keyboardShortcut(.cancelAction)
                Button("Save", action: save).keyboardShortcut("s").buttonStyle(.borderedProminent)
            }
            .padding(12)
        }
        .frame(width: 460, height: 560)
        .environment(\.calendar, store.geometry.calendar)
        .environment(\.locale, store.geometry.locale)
        .onChange(of: draft) { onEdited() }
        .task { isTitleFocused = true } // in onAppear the field isn't in the window yet
        .onChange(of: guestText) { onEdited() }
    }

    private var dateComponents: DatePickerComponents { draft.isAllDay ? .date : [.date, .hourAndMinute] }

    /// Google moves events between calendars with a separate request that the app does not make,
    /// so the calendar can only be chosen for a new event.
    private var calendarPicker: some View {
        Picker("Calendar", selection: $draft.calendarID) {
            ForEach(store.calendars.filter(\.isWritable)) { Text($0.displayName).tag($0.id) }
        }
        .disabled(original != nil)
    }

    @ViewBuilder private var repeatRow: some View {
        if draft.repeatRule != nil {
            Picker("Repeat", selection: Binding(get: { draft.repeatRule ?? SimpleRepeat.none },
                                                set: { draft.repeatRule = $0 })) {
                Text("None").tag(SimpleRepeat.none)
                Text("Daily").tag(SimpleRepeat.daily)
                Text("Weekly").tag(SimpleRepeat.weekly)
                Text("Monthly").tag(SimpleRepeat.monthly)
                Text("Yearly").tag(SimpleRepeat.yearly)
            }
        } else {
            LabeledContent("Repeat") {
                VStack(alignment: .trailing) {
                    Text(draft.isRecurringInstance ? "Part of a series (change the repeat in Google Calendar)"
                                                   : "Custom repeat (edit in Google Calendar)")
                    if let rules = original?.recurrence {
                        Text(rules.joined(separator: "\n")).font(.caption).textSelection(.enabled)
                    }
                }
                .foregroundStyle(.secondary)
            }
        }
    }

    @ViewBuilder private var guestRows: some View {
        TextField("Guests", text: $guestText, prompt: Text("Add email, then Return"))
            .onSubmit(commitGuest)
            .onChange(of: guestText) { if guestText.contains(",") { commitGuest() } }
        ForEach(draft.guests, id: \.self) { guest in
            HStack {
                Text(guest).lineLimit(1)
                Spacer()
                Button { draft.guests.removeAll { $0 == guest } } label: { Image(systemName: "xmark.circle.fill") }
                    .buttonStyle(.borderless)
                    .help("Remove guest")
                    .accessibilityLabel("Remove \(guest)")
            }
        }
    }

    private func commitGuest() {
        for part in guestText.split(separator: ",") {
            let email = part.trimmingCharacters(in: .whitespaces)
            if !email.isEmpty, !draft.guests.contains(email) { draft.guests.append(email) }
        }
        guestText = ""
    }

    private func save() {
        commitGuest() // an address typed but not yet confirmed with Return
        error = draft.validationError()
        guard error == nil else { return }

        var scope = RecurrenceScope.thisEvent
        if original?.recurringEventId != nil {
            guard let choice = Prompts.recurrenceScope(title: "Edit recurring event") else { return }
            scope = choice
        }
        var sendUpdates = SendUpdates.none
        // Also ask when the last guest was removed: Google can tell them.
        if !draft.guests.isEmpty || original?.otherGuests.isEmpty == false {
            guard let choice = Prompts.sendUpdates(title: "Send invitations/updates to guests?") else { return }
            sendUpdates = choice
        }
        let (draft, original, store) = (draft, original, store)
        Task {
            if let original {
                await store.update(original, with: draft, scope: scope, sendUpdates: sendUpdates)
            } else {
                await store.create(draft, sendUpdates: sendUpdates)
            }
        }
        close()
    }
}
