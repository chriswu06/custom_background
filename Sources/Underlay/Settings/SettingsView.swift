import SwiftUI
import UnderlayCore

struct SettingsView: View {
    static let size = CGSize(width: 720, height: 500)

    @Bindable var model: SettingsModel
    let showSignIn: () -> Void

    var body: some View {
        HStack(spacing: 0) {
            List(SettingsModel.Page.allCases, selection: Binding(get: { model.page }, set: { model.page = $0 ?? model.page })) { page in
                Label(page.title, systemImage: page.symbolName)
            }
            .listStyle(.sidebar)
            .frame(width: 170)
            Divider()
            Group {
                switch model.page {
                case .account: AccountPage(model: model, showSignIn: showSignIn)
                case .appearance: AppearancePage(model: model)
                case .shortcuts: ShortcutsPage(model: model)
                case .panels: PanelsPage(model: model)
                case .notifications: NotificationsPage(model: model)
                case .permissions: PermissionsPage()
                case .general: GeneralPage(model: model)
                }
            }
            .formStyle(.grouped)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(width: Self.size.width, height: Self.size.height)
    }
}

/// An explanation below a group of settings.
struct SettingsNote: View {
    let text: String

    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text).foregroundStyle(.secondary).multilineTextAlignment(.leading).frame(maxWidth: .infinity, alignment: .leading)
    }
}
