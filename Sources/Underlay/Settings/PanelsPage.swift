import SwiftUI
import UnderlayCore

/// The panels to switch between, and the chosen one's own settings beside them.
struct PanelsPage: View {
    @Bindable var model: SettingsModel

    var body: some View {
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 0) {
                wheelRow.padding(.horizontal, 10).padding(.top, 10)
                List(selection: $model.panel) {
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
                        .contextMenu { if model.isOn(id) { WheelMenuItems(id: id, favorites: favorites) } }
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

    private var favorites: TabFavorites { model.controller.host.favorites }

    private var wheelRow: some View {
        let isSelected = model.panel == nil
        return Button { model.panel = nil } label: {
            Label("Tab Wheel", systemImage: "circle.grid.cross")
                .foregroundStyle(isSelected ? AnyShapeStyle(.white) : AnyShapeStyle(.primary))
                .padding(.horizontal, 8)
                .frame(maxWidth: .infinity, minHeight: 28, alignment: .leading)
                .background(isSelected ? AnyShapeStyle(Color.accentColor) : AnyShapeStyle(.clear), in: .rect(cornerRadius: 7))
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    @ViewBuilder private var detail: some View {
        if let id = model.panel { panelDetail(id) } else { TabWheelSettings(favorites: favorites, tabs: model.panels.filter(model.isOn)) }
    }

    @ViewBuilder private func panelDetail(_ id: PanelID) -> some View {
        if id == .calendar {
            Form {
                LeaveBySettings(model: model.leaveBy)
                Section {} footer: {
                    SettingsNote("The calendar is always on, and is what Translucent shows. Its calendars and task lists are on the Account page.")
                }
            }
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
