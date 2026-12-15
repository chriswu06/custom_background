import AppKit
import SwiftUI
import UnderlayCore

/// What Underlay announces, and how.
struct NotificationsPage: View {
    let model: SettingsModel
    @State private var missing: [NoticeKind: String] = [:]

    var body: some View {
        Form {
            permission
            if model.alerts.permission != .unavailable {
                Section {
                    LabeledContent("How alerts look") {
                        Button("Send a Test Alert") { model.alerts.show(Self.testAlert) }
                            .disabled(model.alerts.permission == .refused)
                    }
                } footer: {
                    SettingsNote("Shows one Mac alert from Underlay now, with its icon and sound. Clicking it opens the calendar.")
                }
            }
            ForEach(NoticeKind.allCases.filter(model.isOffered), content: section)
            Section {
                LabeledContent("Calendar, Messages, Phone and other apps") {
                    Button("Open System Settings…") { MacAlerts.openSystemSettings() }
                }
                LaunchAtLoginToggle()
            } header: {
                Text("Instead of the original apps")
            } footer: {
                SettingsNote("If another app also announces your events, texts or calls, both will. To keep only Underlay's, turn off that app in System Settings → Notifications; Underlay never changes it. From then on nothing announces them while Underlay isn't running, is signed out or has lost Full Disk Access, so let it launch at login.")
            }
        }
        .task {
            // macOS does not tell an app when these change.
            while !Task.isCancelled {
                await model.alerts.refresh()
                missing = Self.missingApps
                try? await Task.sleep(for: .seconds(2))
            }
        }
    }

    private static var testAlert: Notice {
        Notice(id: "test-\(UUID().uuidString)", kind: .calendar, title: "Underlay", body: "This is how Underlay's alerts look.",
               date: .now, target: .panel(.calendar, item: nil))
    }

    @ViewBuilder private var permission: some View {
        switch model.alerts.permission {
        case .refused:
            Section {
                LabeledContent {
                    Button("Open System Settings…") { MacAlerts.openSystemSettings() }
                } label: {
                    Label("macOS doesn't let Underlay show alerts", systemImage: "exclamationmark.triangle.fill")
                }
            } footer: {
                SettingsNote("Until you allow it there, notices only appear under the bell beside the panel icons.")
            }
        case .unavailable:
            Section { Text("This copy of Underlay can't show Mac alerts, only the list under the bell.").foregroundStyle(.secondary) }
        case .notAsked, .allowed: EmptyView()
        }
    }

    private func section(_ kind: NoticeKind) -> some View {
        Section {
            Toggle(isOn: binding(kind, \.isOn)) { Label(kind.title, systemImage: kind.panel.symbolName) }
            if model.notices(kind).isOn {
                Toggle("List under the bell", isOn: binding(kind, \.inFeed))
                Toggle("Mac alert", isOn: binding(kind, \.asAlert))
                if kind == .calendar {
                    Picker("Remind me", selection: Bindable(model).eventLead) {
                        ForEach(AppSettings.eventLeads, id: \.self) { Text(Self.leadText($0)).tag($0) }
                    }
                }
                if let problem = problem(kind) {
                    Label(problem, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                } else {
                    Label("Working", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
                }
            }
        } footer: {
            SettingsNote(Self.explanation(kind))
        }
    }

    private func binding(_ kind: NoticeKind, _ part: WritableKeyPath<NoticePreferences, Bool>) -> Binding<Bool> {
        Binding { model.notices(kind)[keyPath: part] } set: { model.setNotices(kind, part, $0) }
    }

    private static func leadText(_ minutes: Int) -> String {
        switch minutes {
        case 0: "When it starts"
        case 60: "1 hour before"
        default: "\(minutes) minutes before"
        }
    }

    private static func explanation(_ kind: NoticeKind) -> String {
        switch kind {
        case .calendar: "Before each event with a time, unless you declined it. Once a day, from 8:00, the tasks that are due."
        case .messages: "When a new text arrives, unless its conversation is on screen or muted in Messages. Underlay forgets the text, but a Mac alert also puts it into macOS’s Notification Center."
        case .calls: "When nobody answered a call on any of your devices, some seconds after it stopped ringing. Underlay sees the calls that reach this Mac or that macOS shares with it."
        case .focus: "When a work round or a break ends. During a work round no other alert appears; the one at its end says how many were held back."
        case .terminal: "When a command in the Terminal panel that ran for 30 seconds or longer ends, unless its tab is on screen."
        case .claude: "When a Claude Code session anywhere on this Mac needs you, or finishes work that took 30 seconds or longer, unless you are looking at it."
        case .spotify: "When another song starts, without a sound, unless the Spotify panel is on screen."
        }
    }

    // MARK: What is missing

    private func problem(_ kind: NoticeKind) -> String? {
        if kind == .calendar, let account = model.account {
            guard account.store != nil else { return "You aren't signed in to Google. See the Account page." }
            return model.sources.calendar?.problem
        }
        if kind == .calls { return model.sources.calls?.problem?.callsAdvice }
        if kind == .messages { return model.sources.messages?.problem?.advice }
        return missing[kind]
    }

    private static var missingApps: [NoticeKind: String] {
        var missing: [NoticeKind: String] = [:]
        if ClaudeCommand.find() == nil { missing[.claude] = "Claude Code isn't installed." }
        if NSWorkspace.shared.urlForApplication(withBundleIdentifier: LocalSpotify.bundleID) == nil {
            missing[.spotify] = "The Spotify app isn't installed."
        }
        return missing
    }
}
