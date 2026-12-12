import SwiftUI
import UnderlayCore

/// Which calendars the week shows.
struct CalendarsView: View {
    @Bindable var store: CalendarStore
    let settings: AppSettings

    var body: some View {
        Form {
            if store.calendars.isEmpty {
                Text(store.isLoading ? "Loading calendars…" : "No calendars loaded yet.").foregroundStyle(.secondary)
            }
            ForEach(store.calendars) { calendar in
                Toggle(isOn: isShown(calendar.id)) {
                    HStack(spacing: 8) {
                        Circle().fill(Color(hex: calendar.backgroundColor ?? "#4285f4")).frame(width: 10, height: 10)
                        Text(calendar.displayName).lineLimit(1)
                    }
                }
            }
        }
        .formStyle(.grouped)
        .frame(width: 340, height: 380)
    }

    private func isShown(_ id: String) -> Binding<Bool> {
        Binding(get: { !store.hiddenCalendarIDs.contains(id) }, set: { isOn in
            if isOn { store.hiddenCalendarIDs.remove(id) } else { store.hiddenCalendarIDs.insert(id) }
            settings.hiddenCalendarIDs = store.hiddenCalendarIDs
        })
    }
}
