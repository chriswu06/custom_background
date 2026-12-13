import SwiftUI
import UnderlayCore

/// The Google account, and which of its calendars and task lists the week shows.
struct AccountPage: View {
    let model: SettingsModel
    let showSignIn: () -> Void

    var body: some View {
        Form {
            Section("Google") { accountRow }
            if let store = model.controller.store {
                CalendarSection(store: store, settings: model.settings)
                if let tasks = store.tasks {
                    Section("Google Tasks") { TaskListRows(tasks: tasks, settings: model.settings, account: model.account) }
                }
            }
        }
    }

    @ViewBuilder private var accountRow: some View {
        if let account = model.account {
            switch account.phase {
            case .starting:
                Text("Connecting…").foregroundStyle(.secondary)
            case .signedIn:
                // The main calendar is named after the account's address.
                LabeledContent(account.store?.calendars.first { $0.primary == true }?.id ?? "Signed in") {
                    Button("Sign Out") { Task { await account.signOut() } }
                }
            case .needsClient, .signedOut, .waitingForBrowser:
                LabeledContent("Not signed in") { Button("Sign In…", action: showSignIn) }
            }
        } else {
            Text("Made-up data, without an account.").foregroundStyle(.secondary)
        }
    }
}

private struct CalendarSection: View {
    @Bindable var store: CalendarStore
    let settings: AppSettings

    var body: some View {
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
