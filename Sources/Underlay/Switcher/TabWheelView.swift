import SwiftUI
import UnderlayCore

/// The wheel as the shortcut opens it.
struct TabWheelView: View {
    let state: SwitcherState
    @Environment(\.accessibilityReduceMotion) private var isStill
    @State private var isOpen = false

    var body: some View {
        TabWheelRing(tabs: state.tabs, highlighted: state.pointedAt) {
            if let index = state.pointedAt, state.tabs.indices.contains(index) {
                Text(state.tabs[index].title).font(.title3.weight(.semibold))
            } else {
                Text(state.hint).font(.callout).foregroundStyle(.secondary)
            }
        }
        .scaleEffect(isOpen || isStill ? 1 : 0.88)
        .opacity(isOpen || isStill ? 1 : 0)
        .onAppear { withAnimation(.easeOut(duration: 0.12)) { isOpen = true } }
    }
}

/// The slices with their tabs, and something in the middle.
struct TabWheelRing<Middle: View>: View {
    let tabs: [PanelID]
    let highlighted: Int?
    var pinned: [PanelID] = []
    /// A slice whose tab is being dragged, and how far.
    var dragged: (index: Int, by: CGSize)?
    @ViewBuilder let middle: Middle

    private var layout: TabWheelLayout { TabWheelLayout(count: tabs.count) }

    var body: some View {
        ZStack {
            ForEach(Array(tabs.enumerated()), id: \.element) { index, id in
                slice(index, id)
            }
            middle
                .multilineTextAlignment(.center)
                .lineLimit(2)
                .minimumScaleFactor(0.8)
                .frame(width: TabWheelLayout.middle - 20)
        }
        .frame(width: TabWheelLayout.diameter, height: TabWheelLayout.diameter)
    }

    private func slice(_ index: Int, _ id: PanelID) -> some View {
        let isChosen = index == highlighted, isDragged = index == dragged?.index
        let center = layout.center(of: index), rim = layout.rim(of: index)
        return ZStack {
            WheelSlice(layout: layout, index: index)
                .fill(isChosen ? AnyShapeStyle(Color.accentColor.gradient) : AnyShapeStyle(.primary.opacity(0.07)))
            VStack(spacing: 4) {
                Image(systemName: id.symbolName).font(.system(size: 19)).frame(height: 24)
                Text(id.title).font(.system(size: 11, weight: .medium)).lineLimit(1)
            }
            .offset(x: center.x, y: center.y)
            .offset(isDragged ? dragged?.by ?? .zero : .zero)
            HStack(spacing: 1) {
                if pinned.contains(id) { Image(systemName: "pin.fill").font(.system(size: 8)) }
                Text("\(index + 1)").font(.system(size: 10, weight: .medium)).monospacedDigit()
            }
            .opacity(0.7)
            .offset(x: rim.x, y: rim.y)
        }
        .foregroundStyle(isChosen ? AnyShapeStyle(.white) : AnyShapeStyle(.primary))
        .zIndex(isDragged ? 1 : 0)
    }
}

/// One slice of the ring, with a small gap on each side.
struct WheelSlice: Shape {
    let layout: TabWheelLayout
    let index: Int

    func path(in rect: CGRect) -> Path {
        let center = CGPoint(x: rect.midX, y: rect.midY), outer = TabWheelLayout.diameter / 2 - 5, inner = TabWheelLayout.middle / 2
        guard layout.count > 1 else {
            var ring = Path()
            ring.addArc(center: center, radius: (outer + inner) / 2, startAngle: .zero, endAngle: .degrees(360), clockwise: false)
            return ring.strokedPath(StrokeStyle(lineWidth: outer - inner))
        }
        let middle = Double(index) * layout.width - 90
        // The gap is as wide at the rim as in the middle.
        func edge(_ radius: CGFloat) -> Double { layout.width / 2 - asin(1.5 / radius) * 180 / .pi }
        var path = Path()
        path.addArc(center: center, radius: outer, startAngle: .degrees(middle - edge(outer)), endAngle: .degrees(middle + edge(outer)), clockwise: false)
        path.addArc(center: center, radius: inner, startAngle: .degrees(middle + edge(inner)), endAngle: .degrees(middle - edge(inner)), clockwise: true)
        path.closeSubpath()
        return path
    }
}

/// "Add to Wheel" and "Remove from Wheel" for one tab, as the content of a menu.
struct WheelMenuItems: View {
    let id: PanelID
    let favorites: TabFavorites

    var body: some View {
        let isOnWheel = favorites.wheel.tabs.contains(id), isPinned = favorites.isPinned(id)
        if !isPinned {
            if favorites.wheel.isFull {
                Menu("Add to Wheel in Place of") {
                    ForEach(favorites.wheel.pinned) { other in Button(other.title) { favorites.add(id, inPlaceOf: other) } }
                }
            } else {
                Button(isOnWheel ? "Keep on Wheel" : "Add to Wheel") { favorites.add(id) }
            }
        }
        if isOnWheel || isPinned { Button("Remove from Wheel") { favorites.remove(id) } }
    }
}
