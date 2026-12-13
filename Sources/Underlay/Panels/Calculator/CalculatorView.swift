import AppKit
import SwiftUI
import UnderlayCore

struct CalculatorView: View {
    let model: CalculatorModel
    let keyboard: LineKeyboard
    let overlay: OverlayState
    let pasteboard: NSPasteboard

    private static let smallestList = 240.0
    private static let smallestGraph = 240.0

    var body: some View {
        VStack(spacing: 0) {
            PanelHeader(title: "Calculator", overlay: overlay) { controls }
            Divider()
            GeometryReader { space in
                HStack(spacing: 0) {
                    if model.isListShown {
                        LineList(model: model, keyboard: keyboard, pasteboard: pasteboard)
                            .frame(width: listWidth(in: space.size.width))
                        ColumnDivider(width: listWidth(in: space.size.width)) { model.listWidth = limited($0, in: space.size.width) }
                    }
                    GraphPane(model: model)
                }
            }
        }
        .task(id: model.isPlaying) { await play() }
    }

    @ViewBuilder private var controls: some View {
        Button { keyboard.focus(model.insertLine(after: model.lines.last?.id)) } label: { Image(systemName: "plus") }
            .help("Add a line")
            .accessibilityLabel("Add a line")
            .disabled(!model.isListShown)
        Button {
            model.isKeypadShown.toggle()
            if model.isKeypadShown { model.isListShown = true }
        } label: {
            Image(systemName: "circle.grid.3x3.fill").foregroundStyle(isKeypadVisible ? Color.accentColor : .secondary)
        }
        .help(isKeypadVisible ? "Hide the keypad" : "Show the keypad")
        .accessibilityLabel(isKeypadVisible ? "Hide the keypad" : "Show the keypad")
        Button { model.isListShown.toggle() } label: { Image(systemName: "sidebar.left") }
            .help(model.isListShown ? "Hide the lines" : "Show the lines")
            .accessibilityLabel(model.isListShown ? "Hide the lines" : "Show the lines")
    }

    private var isKeypadVisible: Bool { model.isKeypadShown && model.isListShown }

    /// The user's width, as far as the window has room for it.
    private func listWidth(in total: Double) -> Double { limited(model.listWidth, in: total) }

    private func limited(_ width: Double, in total: Double) -> Double {
        max(Self.smallestList, min(width, total - Self.smallestGraph))
    }

    /// Moves playing sliders until the last one stops.
    private func play() async {
        let clock = ContinuousClock()
        var last = clock.now
        while model.isPlaying, !Task.isCancelled {
            try? await Task.sleep(for: .milliseconds(16))
            let now = clock.now
            // After a pause of the whole app the slider goes on where it was.
            model.advancePlaying(by: min((now - last) / .seconds(1), 0.1))
            last = now
        }
    }
}

/// The line between two columns, to be dragged.
private struct ColumnDivider: View {
    let width: Double
    let resize: (Double) -> Void
    @State private var start: Double?

    var body: some View {
        Divider()
            .overlay {
                Color.clear
                    .frame(width: 9)
                    .contentShape(Rectangle())
                    .onHover { $0 ? NSCursor.resizeLeftRight.push() : NSCursor.pop() }
                    .gesture(DragGesture(minimumDistance: 1, coordinateSpace: .global)
                        .onChanged { drag in
                            let start = start ?? width
                            self.start = start
                            resize(start + drag.translation.width)
                        }
                        .onEnded { _ in start = nil })
            }
            .zIndex(1)
            .accessibilityElement()
            .accessibilityLabel("Width of the lines")
            .accessibilityValue("\(Int(width)) points")
            .accessibilityAdjustableAction { resize(width + ($0 == .increment ? 20 : -20)) }
    }
}
