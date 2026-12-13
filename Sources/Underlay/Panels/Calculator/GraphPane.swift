import SwiftUI
import UnderlayCore

/// The graph with its buttons.
struct GraphPane: View {
    let model: CalculatorModel
    /// What + and − change.
    @State private var axes = GraphViewport.Axes.both

    var body: some View {
        Graph(model: model, scene: GraphScene(model))
            .overlay(alignment: .bottomTrailing) { controls.padding(10) }
            .clipped()
    }

    private var controls: some View {
        VStack(spacing: 0) {
            button("plus", "Zoom in") { model.zoom(by: 1.5, axes: axes) }
            button("minus", "Zoom out") { model.zoom(by: 1 / 1.5, axes: axes) }
            Menu {
                Picker("Zoom", selection: $axes) {
                    Text("Both Axes").tag(GraphViewport.Axes.both)
                    Text("x Only").tag(GraphViewport.Axes.x)
                    Text("y Only").tag(GraphViewport.Axes.y)
                }
                .pickerStyle(.inline)
            } label: {
                Image(systemName: axesSymbol).frame(width: 28, height: 26).contentShape(Rectangle())
            }
            .menuStyle(.button)
            .menuIndicator(.hidden)
            .help("What the zoom buttons change. When scrolling, hold ⌥ for x only or ⇧ for y only.")
            .accessibilityLabel("Axes to zoom")
            button("house", "Back to the start", action: model.showHome)
        }
        .buttonStyle(.plain)
        .background(.regularMaterial, in: .rect(cornerRadius: 8))
        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(.separator))
        .fixedSize()
    }

    private var axesSymbol: String {
        switch axes {
        case .both: "arrow.up.left.and.down.right.magnifyingglass"
        case .x: "arrow.left.and.right"
        case .y: "arrow.up.and.down"
        }
    }

    private func button(_ symbol: String, _ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { Image(systemName: symbol).frame(width: 28, height: 26).contentShape(Rectangle()) }
            .help(title)
            .accessibilityLabel(title)
    }
}

/// Everything the graph draws.
struct GraphScene {
    var viewport = GraphViewport.home
    var curves: [GraphCurve] = []
    var points: [GraphDot] = []
    var dots: [GraphDot] = []
    /// Texts beside some of the dots.
    var labels: [(dot: GraphDot, text: String)] = []
    var trace: (dot: GraphDot, text: String)?
    var description = ""

    @MainActor init(_ model: CalculatorModel) {
        viewport = model.viewport
        curves = model.curves
        points = model.plottedPoints
        dots = model.dots
        labels = model.labeledDots.map { ($0, model.text(of: $0.point)) }
        if let trace = model.trace, let point = model.tracedPoint, let curve = curves.first(where: { $0.line == trace.line }) {
            self.trace = (GraphDot(point: point, kinds: [], lines: [trace.line], color: curve.color), model.text(of: point))
        }
        description = model.graphDescription
    }

    init() {}
}

private struct Graph: NSViewRepresentable {
    let model: CalculatorModel
    let scene: GraphScene

    func makeNSView(context: Context) -> GraphView { GraphView(model: model) }
    func updateNSView(_ view: GraphView, context: Context) { view.scene = scene }
}
