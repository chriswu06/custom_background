import SwiftUI
import UnderlayCore

/// Which calendars and task lists the week shows.
struct CalendarsView: View {
    static let size = CGSize(width: 340, height: 460)

    @Bindable var store: CalendarStore
    let settings: AppSettings
    /// Nil in demo mode.
    let account: AccountSession?

    var body: some View {
        Form {
            Section("Calendars") {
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
            if let tasks = store.tasks {
                Section("Google Tasks") { TaskListRows(tasks: tasks, settings: settings, account: account) }
            }
        }
        .formStyle(.grouped)
        .frame(width: Self.size.width, height: Self.size.height)
    }

    private func isShown(_ id: String) -> Binding<Bool> {
        Binding(get: { !store.hiddenCalendarIDs.contains(id) }, set: { isOn in
            if isOn { store.hiddenCalendarIDs.remove(id) } else { store.hiddenCalendarIDs.insert(id) }
            settings.hiddenCalendarIDs = store.hiddenCalendarIDs
        })
    }
}

/// The task lists with their switches, or what is missing to show them.
private struct TaskListRows: View {
    private static let enablePage = URL(string: "https://console.cloud.google.com/apis/library/tasks.googleapis.com")!

    @Bindable var tasks: TaskStore
    let settings: AppSettings
    let account: AccountSession?

    var body: some View {
        switch tasks.access {
        case .checking:
            Text(tasks.banner ?? "Loading task lists…").foregroundStyle(.secondary)
        case .on:
            ForEach(tasks.lists) { list in
                Toggle(list.title ?? "Tasks", isOn: isShown(list.id))
            }
        case .needsPermission:
            if let account { permission(account) }
        case .apiOff:
            Text("The Google Tasks API is off in your Google Cloud project. Turn it on, then wait a few minutes.")
                .foregroundStyle(.secondary)
            Link("Open Google Cloud Console", destination: Self.enablePage)
        }
    }

    @ViewBuilder private func permission(_ account: AccountSession) -> some View {
        if account.isSigningInAgain {
            HStack {
                ProgressView().controlSize(.small)
                Text("Waiting for browser…")
                Spacer()
                Button("Cancel") { account.cancelSignIn() }
            }
        } else {
            Text("Google needs your permission once more to show and change your tasks.").foregroundStyle(.secondary)
            Button("Turn On Google Tasks…") { Task { await account.signInAgain() } }
            if let message = account.message {
                Text(message).foregroundStyle(.red).textSelection(.enabled)
            }
        }
    }

    private func isShown(_ id: String) -> Binding<Bool> {
        Binding(get: { !tasks.hiddenListIDs.contains(id) }, set: { isOn in
            if isOn { tasks.hiddenListIDs.remove(id) } else { tasks.hiddenListIDs.insert(id) }
            settings.hiddenTaskListIDs = tasks.hiddenListIDs
        })
    }
}
