import SwiftUI
import UnderlayCore

/// One field, and below it what the text becomes. Return, ⇧Return, ⇥ and Esc are handled by `QuickCapture`.
struct QuickCaptureView: View {
    static let barHeight: CGFloat = 46
    static let size = CGSize(width: 480, height: 220)

    @Bindable var model: CaptureModel
    let save: () -> Void
    @FocusState private var isTyping: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            bar.padding(.horizontal, 14).frame(height: Self.barHeight)
            TextField(model.kind == .note ? "Write a note" : "Add a task", text: $model.text, axis: .vertical)
                .textFieldStyle(.plain)
                .font(.title3)
                .lineLimit(5)
                .focused($isTyping)
                .padding(.horizontal, 16)
                .padding(.top, 14)
            Spacer(minLength: 8)
            footer.padding(.horizontal, 16).padding(.bottom, 12)
        }
        .frame(width: Self.size.width, height: Self.size.height, alignment: .top)
        .contentShape(.rect)
        .onTapGesture { isTyping = true }
        .onAppear { isTyping = true }
    }

    private var bar: some View {
        HStack(spacing: 10) {
            Picker("Save as", selection: $model.kind) {
                ForEach(CaptureModel.Kind.allCases) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .fixedSize()
            .help("⇥ changes it")
            Spacer(minLength: 0)
            if model.kind == .task, model.missing == nil {
                Picker("Day", selection: $model.day) {
                    ForEach(model.days, id: \.self) { Text(name(of: $0)).tag($0) }
                }
                .labelsHidden()
                .fixedSize()
                if model.lists.count > 1 {
                    Picker("List", selection: $model.listID) {
                        ForEach(model.lists) { Text($0.title ?? "Tasks").tag($0.id) }
                    }
                    .labelsHidden()
                    .frame(maxWidth: 150)
                }
            }
        }
    }

    private var footer: some View {
        HStack(spacing: 10) {
            if let problem = model.problem ?? model.missing {
                Text(problem).foregroundStyle(model.problem == nil ? AnyShapeStyle(.secondary) : AnyShapeStyle(.red)).lineLimit(2)
            } else {
                Text("⇧↩ new line   ⇥ \(model.kind == .note ? "task" : "note")   esc close").foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
            if model.isSaving { ProgressView().controlSize(.small) }
            Button("Save ↩", action: save)
                .disabled(model.isSaving || model.missing != nil || model.text.allSatisfy(\.isWhitespace))
        }
        .font(.callout)
    }

    private func name(of day: Date) -> String {
        switch model.days.firstIndex(of: day) {
        case 0: "Today"
        case 1: "Tomorrow"
        default: day.formatted(.dateTime.weekday(.wide).day().month(.abbreviated))
        }
    }
}
