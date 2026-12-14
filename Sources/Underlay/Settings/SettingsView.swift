import SwiftUI
import UnderlayCore

struct SettingsView: View {
    static let size = CGSize(width: 760, height: 560)
    static let bandHeight: CGFloat = 44
    private static let listWidth: CGFloat = 176

    @Bindable var model: SettingsModel
    let showSignIn: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            WindowDragHandle()
                .frame(height: Self.bandHeight)
                .overlay(alignment: .leading) {
                    Text(model.page.title).font(.title3.weight(.semibold))
                        .padding(.leading, Self.listWidth + 20)
                        .allowsHitTesting(false)
                        .accessibilityAddTraits(.isHeader)
                }
            HStack(spacing: 0) {
                pages.frame(width: Self.listWidth)
                Divider()
                page
                    .formStyle(.grouped)
                    .scrollContentBackground(.hidden)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .frame(width: Self.size.width, height: Self.size.height)
        .ignoresSafeArea()
    }

    private var pages: some View {
        VStack(spacing: 2) {
            ForEach(SettingsModel.Page.allCases) { page in
                let isSelected = page == model.page
                Button { model.page = page } label: {
                    HStack(spacing: 8) {
                        Image(systemName: page.symbolName).frame(width: 20)
                        Text(page.title)
                        Spacer(minLength: 0)
                    }
                    .fontWeight(isSelected ? .medium : .regular)
                    .foregroundStyle(isSelected ? AnyShapeStyle(.white) : AnyShapeStyle(.primary))
                    .padding(.horizontal, 8)
                    .frame(height: 30)
                    // The same as Front's tabs.
                    .background(isSelected ? AnyShapeStyle(Color.accentColor) : AnyShapeStyle(.clear), in: .rect(cornerRadius: 7))
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .focusable(false)
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 10)
        .padding(.top, 10)
        .focusable()
        .focusEffectDisabled()
        .onMoveCommand { direction in
            let all = SettingsModel.Page.allCases
            guard direction == .up || direction == .down, let place = all.firstIndex(of: model.page) else { return }
            model.page = all[min(max(place + (direction == .down ? 1 : -1), 0), all.count - 1)]
        }
    }

    @ViewBuilder private var page: some View {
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
}

/// An explanation below a group of settings.
struct SettingsNote: View {
    let text: String

    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text).foregroundStyle(.secondary).multilineTextAlignment(.leading).frame(maxWidth: .infinity, alignment: .leading)
    }
}
