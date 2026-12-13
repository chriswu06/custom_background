import SwiftUI
import UnderlayCore

struct ShortcutsPage: View {
    let model: SettingsModel

    var body: some View {
        Form {
            Section {
                row(.cycle)
                if model.isHotKeyTaken, model.recording == nil {
                    Text("Another app uses \(model.shortcuts[.cycle].title), so it does nothing here. Choose other keys.")
                        .foregroundStyle(.red)
                }
            } footer: {
                SettingsNote("Works everywhere: Invisible, Translucent, Front.")
            }
            Section {
                row(.previous)
                row(.next)
            } footer: {
                SettingsNote("In Front, while you are not typing in a panel.")
            }
            Section {
                row(.previousAlways)
                row(.nextAlways)
            }
            HStack {
                Spacer()
                Button("Restore Defaults") { model.restoreShortcuts() }.disabled(model.shortcuts == .standard)
            }
        }
        .onDisappear { model.stopRecording() }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didResignKeyNotification)) { _ in model.stopRecording() }
    }

    @ViewBuilder private func row(_ role: PanelShortcuts.Role) -> some View {
        let isRecording = model.recording == role
        LabeledContent(role.title) {
            Button(isRecording ? "Press the new keys…" : model.shortcuts[role].title) {
                if isRecording { model.stopRecording() } else { model.record(role) }
            }
            .help(isRecording ? "Esc cancels" : "Click to change")
        }
        if let refusal = model.refusal, refusal.role == role {
            Text(refusal.reason).foregroundStyle(.red)
        }
    }
}
