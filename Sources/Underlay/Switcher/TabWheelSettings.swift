import SwiftUI
import UnderlayCore

/// The wheel in Settings → Panels: click a tab to pin it or let it go, drag it onto another to swap them.
struct TabWheelSettings: View {
    let favorites: TabFavorites
    /// Every tab that is turned on.
    let tabs: [PanelID]
    @State private var drag: (index: Int, by: CGSize, over: Int?)?

    private var wheel: [PanelID] { favorites.wheel.tabs }
    private var layout: TabWheelLayout { TabWheelLayout(count: wheel.count) }

    var body: some View {
        VStack(spacing: 14) {
            TabWheelRing(tabs: wheel, highlighted: drag?.over, pinned: favorites.wheel.pinned, dragged: drag.map { ($0.index, $0.by) }) {
                Text("\(wheel.filter(favorites.isPinned).count) pinned").font(.callout).foregroundStyle(.secondary)
            }
            .overlay { ForEach(Array(wheel.enumerated()), id: \.element) { handle($0.offset, $0.element) } }
            .coordinateSpace(.named("wheel"))
            SettingsNote("Click a tab to pin it or let it go, and drag it onto another to swap them. Tabs without a pin are those you use most, chosen once a day.")
                .font(.callout)
                .fixedSize(horizontal: false, vertical: true)
            let others = tabs.filter { !wheel.contains($0) }
            Menu("Add Tab") {
                ForEach(others) { id in
                    if favorites.wheel.isFull {
                        Menu(id.title) { WheelMenuItems(id: id, favorites: favorites) }
                    } else {
                        Button(id.title) { favorites.add(id) }
                    }
                }
            }
            .fixedSize()
            .disabled(others.isEmpty)
        }
        .padding(16)
        .frame(maxHeight: .infinity, alignment: .top)
        .onAppear { favorites.refresh() }
    }

    /// The invisible part of a slice that takes clicks, drags and VoiceOver's actions.
    private func handle(_ index: Int, _ id: PanelID) -> some View {
        let isPinned = favorites.isPinned(id)
        return Color.clear
            .contentShape(WheelSlice(layout: layout, index: index))
            .gesture(DragGesture(minimumDistance: 0, coordinateSpace: .named("wheel"))
                .onChanged { value in
                    guard drag != nil || hypot(value.translation.width, value.translation.height) > 4 else { return }
                    let over = slice(at: value.location)
                    drag = (index, value.translation, over == index ? nil : over)
                }
                .onEnded { value in
                    let target = slice(at: value.location), wasDragged = drag != nil
                    drag = nil
                    if !wasDragged { favorites.togglePin(id) } else if let target, target != index { favorites.swap(id, wheel[target]) }
                })
            .contextMenu { WheelMenuItems(id: id, favorites: favorites) }
            .help(isPinned ? "\(id.title) is pinned" : id.title)
            .accessibilityElement()
            .accessibilityLabel("\(index + 1), \(id.title)")
            .accessibilityValue(isPinned ? "pinned" : "not pinned")
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { favorites.togglePin(id) }
            .accessibilityAction(named: "Move Clockwise") { favorites.swap(id, wheel[(index + 1) % wheel.count]) }
            .accessibilityAction(named: "Remove from Wheel") { favorites.remove(id) }
    }

    private func slice(at point: CGPoint) -> Int? {
        layout.slice(at: CGPoint(x: point.x - TabWheelLayout.diameter / 2, y: point.y - TabWheelLayout.diameter / 2))
    }
}
