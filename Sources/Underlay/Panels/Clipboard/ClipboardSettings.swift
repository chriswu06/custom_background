import SwiftUI
import UnderlayCore

struct ClipboardSettings: View {
    let history: ClipboardHistory

    var body: some View {
        @Bindable var history = history
        Section {
            if history.status == .notStarted {
                LabeledContent("Recording") { Text("Not started") }
            } else {
                Toggle("Record what is copied", isOn: Binding(get: { !history.isPaused }, set: { history.isPaused = !$0 }))
            }
            Picker("Keep at most", selection: $history.limit) {
                ForEach(ClipboardHistory.limits, id: \.self) { Text("\($0.formatted()) items").tag($0) }
            }
            LabeledContent("History") {
                Text("\(history.items.count.formatted()) items, \(history.size.formatted(.byteCount(style: .file)))")
                Button("Clear All…") { ClipboardView.clearAll(history) }.disabled(history.items.isEmpty)
            }
        } footer: {
            SettingsNote("The history stays on this Mac, also while the panel is turned off, and Time Machine leaves it out. All items together take up to 500 MB, one item up to 10 MB. The oldest go first.")
        }
    }
}
