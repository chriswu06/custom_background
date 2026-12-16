import SwiftUI
import UnderlayCore

struct ShortcutsPage: View {
    let model: SettingsModel

    var body: some View {
        Form {
            Section {
                row(.cycle)
            } footer: {
                SettingsNote("Works everywhere: Invisible, Translucent, Front.")
            }
            Section {
                row(.wheel)
                row(.palette)
            } footer: {
                SettingsNote("In every app. Hold the keys of the wheel, move toward a tab and let go, or tap them and then click or press 1 to 8. Pressed twice, they search all tabs.")
            }
            Section {
                row(.capture)
            } footer: {
                SettingsNote("In every app. A small window for a note or a task; Return saves it.")
            }
            Section {
                row(.slide)
            } footer: {
                SettingsNote("In every app, also one in full screen: Underlay slides in from the right edge of the screen, a third of it wide, with the tab you used there last and the icons of all tabs; the shortcuts of Front and the tab wheel work in it too. The same keys or a click in another app slide it away, and so does Esc in a tab that has no use for it. Its pin keeps it open while you work in another app, until you unpin it or press the keys. In Front they leave Front; with Front on half the screen, they give its half the keyboard.")
            }
            Section {
                row(.half)
            } footer: {
                SettingsNote("In every app: Front goes from the whole screen to a half, or from a half to the whole screen, and comes up with the keyboard if it wasn’t shown. The half is the one chosen in Settings → Appearance → Front, the left one until you choose one. Also in the menu bar: Underlay’s icon → Front.")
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
        if model.takenKeys.contains(role), model.recording == nil {
            Text("Another app uses \(model.shortcuts[role].title), so it does nothing here. Choose other keys.")
                .foregroundStyle(.red)
        }
    }
}
