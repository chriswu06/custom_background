import SwiftUI
import UnderlayCore

/// The panel follows the defaults, so a change here applies at once.
struct TerminalSettingsView: View {
    @AppStorage(TerminalPreferences.Key.fontSize) private var fontSize = TerminalPreferences.standard.fontSize
    @AppStorage(TerminalPreferences.Key.optionAsMeta) private var optionAsMeta = TerminalPreferences.standard.optionAsMeta
    @AppStorage(TerminalPreferences.Key.scrollback) private var scrollback = TerminalPreferences.standard.scrollback

    var body: some View {
        Group { rows }.multilineTextAlignment(.leading)
    }

    @ViewBuilder private var rows: some View {
        Section {
            Stepper("Text size: \(Int(fontSize))", value: $fontSize, in: TerminalPreferences.fontSizes)
        } footer: {
            SettingsNote("Also with ⌘+ and ⌘−, and ⌘0 for the usual size.")
        }
        Section {
            Toggle("Use Option as Meta key", isOn: $optionAsMeta)
        } footer: {
            SettingsNote("Some terminal programs have shortcuts with Meta. While this is on, Option can’t type accents and special characters.")
        }
        Section {
            Picker("Lines kept for scrolling back", selection: $scrollback) {
                ForEach(choices, id: \.self) { Text($0, format: .number).tag($0) }
            }
        } footer: {
            SettingsNote("In each tab. More lines use more memory.")
        }
        Section {
            LabeledContent("In Underlay") { Text("code .").monospaced().textSelection(.enabled) }
            LabeledContent("In VS Code itself") { Text("code --vscode .").monospaced().textSelection(.enabled) }
        } header: {
            Text("Opening a folder")
        } footer: {
            SettingsNote("Only in this terminal, and with zsh, the Mac’s usual shell. Files and other options always go to VS Code itself.")
        }
    }

    private var choices: [Int] { Set([1_000, 10_000, 50_000, 200_000, scrollback]).sorted() }
}
