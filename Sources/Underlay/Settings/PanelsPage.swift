import SwiftUI
import UnderlayCore

/// The panels to switch between, and the chosen one's own settings beside them.
struct PanelsPage: View {
    let model: SettingsModel
    @State private var selection: PanelID? = .calendar

    var body: some View {
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 0) {
                List(selection: $selection) {
                    ForEach(model.panels) { id in
                        HStack {
                            Label(id.title, systemImage: id.symbolName)
                            Spacer()
                            Toggle(id.title, isOn: Binding(get: { model.isOn(id) }, set: { model.setOn(id, $0) }))
                                .labelsHidden()
                                .toggleStyle(.switch)
                                .controlSize(.mini)
                                .disabled(id == .calendar)
                        }
                    }
                    .onMove(perform: model.movePanels)
                }
                Text("Drag to change the order.").font(.caption).foregroundStyle(.secondary).padding(10)
            }
            .frame(width: 210)
            Divider()
            detail.frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    @ViewBuilder private var detail: some View {
        let id = selection ?? .calendar
        if id == .calendar {
            note("The calendar is always on, and is what Translucent shows. Its calendars and task lists are on the Account page.")
        } else if !model.isOn(id) {
            note("\(id.title) is off.")
        } else if let settings = PanelRegistry.types[id]?.settingsView(context: model.controller.host.context) {
            Form { settings }.id(id)
        } else {
            note("\(id.title) has no settings of its own.")
        }
    }

    private func note(_ text: String) -> some View {
        Text(text).foregroundStyle(.secondary).multilineTextAlignment(.center).padding(24)
    }
}
