import SwiftUI
import UnderlayCore

/// Every tab in a list, with a field that filters it. ↑ ↓, Return and Esc are handled by the switcher.
struct TabPaletteView: View {
    static let fieldHeight: CGFloat = 46
    static let size = CGSize(width: 360, height: fieldHeight + 1 + 10 * rowHeight + 2 * padding)
    private static let rowHeight: CGFloat = 32
    private static let padding: CGFloat = 8

    @Bindable var state: SwitcherState
    @FocusState private var isTyping: Bool

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary).accessibilityHidden(true)
                TextField("Search Tabs", text: $state.palette.query)
                    .textFieldStyle(.plain)
                    .font(.title3)
                    .focused($isTyping)
            }
            .padding(.horizontal, 16)
            .frame(height: Self.fieldHeight)
            results.padding(.top, 1)
        }
        .frame(width: Self.size.width, height: Self.size.height, alignment: .top)
        .onAppear { isTyping = true }
    }

    @ViewBuilder private var results: some View {
        if state.palette.results.isEmpty {
            Text("No tab has this name.").foregroundStyle(.secondary).frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            ScrollViewReader { scroll in
                ScrollView {
                    VStack(spacing: 0) { ForEach(state.palette.results) { row($0) } }.padding(Self.padding)
                }
                .onChange(of: state.palette.choice) { _, id in if let id { scroll.scrollTo(id) } }
            }
        }
    }

    private func row(_ id: PanelID) -> some View {
        PaletteRow(id: id, isSelected: id == state.palette.choice) { state.choose(id) }.frame(height: Self.rowHeight)
    }
}

private struct PaletteRow: View {
    let id: PanelID
    let isSelected: Bool
    let open: () -> Void
    @State private var isPointedAt = false

    var body: some View {
        Button(action: open) {
            HStack(spacing: 10) {
                Image(systemName: id.symbolName).frame(width: 22)
                Text(id.title)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 10)
            .frame(maxHeight: .infinity)
            .foregroundStyle(isSelected ? AnyShapeStyle(.white) : AnyShapeStyle(.primary))
            .background(isSelected ? AnyShapeStyle(Color.accentColor) : AnyShapeStyle(.primary.opacity(isPointedAt ? 0.08 : 0)), in: .rect(cornerRadius: 7))
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .focusable(false)
        .onHover { isPointedAt = $0 }
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}
