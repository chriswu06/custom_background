import AppKit
import SwiftUI
import UnderlayCore

/// The calculator's lines, with the keypad below them.
struct LineList: View {
    let model: CalculatorModel
    let keyboard: LineKeyboard
    let pasteboard: NSPasteboard

    @State private var offersUndo = false

    var body: some View {
        VStack(spacing: 0) {
            ScrollViewReader { scroll in
                ScrollView {
                    VStack(spacing: 0) {
                        ForEach(model.lines) { line in
                            LineRow(line: line, model: model, keyboard: keyboard, pasteboard: pasteboard)
                            Divider().padding(.leading, 34)
                        }
                    }
                    // Below the last line: go on there.
                    Color.clear.frame(height: 60).contentShape(Rectangle())
                        .onTapGesture { keyboard.focus(model.startLine(with: "")) }
                        .accessibilityHidden(true)
                }
                .onChange(of: keyboard.current) { _, id in if let id { scroll.scrollTo(id) } }
            }
            if offersUndo, let line = model.lastDeleted { undoBar(line) }
            if model.isKeypadShown {
                Divider()
                Keypad(model: model, keyboard: keyboard)
            }
        }
        .task(id: model.lastDeleted?.id) {
            offersUndo = model.lastDeleted != nil
            try? await Task.sleep(for: .seconds(10))
            if !Task.isCancelled { offersUndo = false }
        }
    }

    private func undoBar(_ line: CalculatorLine) -> some View {
        HStack {
            Text("Deleted \(line.text)").lineLimit(1).foregroundStyle(.secondary)
            Spacer()
            Button("Undo") { model.undoDelete() }.buttonStyle(.link)
        }
        .font(.callout)
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(.quaternary.opacity(0.5))
    }
}

private struct LineRow: View {
    let line: CalculatorLine
    let model: CalculatorModel
    let keyboard: LineKeyboard
    let pasteboard: NSPasteboard

    @State private var isHovered = false
    @State private var isCopied = false

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                ZStack { marker }.frame(width: 18, height: 18)
                LineField(line: line, model: model, keyboard: keyboard)
                if let answer = model.answer(of: line.id) { answerButton(answer) }
                if isHovered || keyboard.current == line.id, model.lines.count > 1 || !line.text.isEmpty {
                    Button { model.delete(line.id) } label: { Image(systemName: "xmark").font(.caption) }
                        .buttonStyle(.borderless)
                        .help("Delete this line")
                        .accessibilityLabel("Delete this line")
                }
            }
            Group {
                if let message = model.message(of: line.id) { problem(message) }
                if let range = model.slider(of: line.id), let value = model.sliderValue(of: line.id) {
                    LineSlider(line: line.id, name: line.text, value: value, range: range, model: model)
                }
            }
            .padding(.leading, 26)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(Color.primary.opacity(keyboard.current == line.id ? 0.06 : 0))
        .contentShape(Rectangle())
        .onHover { isHovered = $0 }
        .contextMenu {
            if isDrawn {
                Button(line.isHidden ? "Show on the Graph" : "Hide on the Graph") { model.toggleHidden(line.id) }
                Menu("Color") { colors }
            }
            Button("Delete Line") { model.delete(line.id) }
        }
        .accessibilityElement(children: .contain)
        .accessibilityAction(named: "Delete Line") { model.delete(line.id) }
    }

    private var isDrawn: Bool {
        switch model.result(of: line.id) {
        case .curve, .point: true
        default: false
        }
    }

    // MARK: In front of the line

    @ViewBuilder private var marker: some View {
        if isDrawn {
            let color = Color(nsColor: CurveColor[line.color ?? 0])
            Menu { colors } label: {
                Circle()
                    .fill(color.opacity(line.isHidden ? 0 : 1))
                    .overlay(Circle().strokeBorder(color, lineWidth: 2))
                    .frame(width: 15, height: 15)
                    .contentShape(Rectangle())
            } primaryAction: {
                model.toggleHidden(line.id)
            }
            .menuStyle(.button)
            .buttonStyle(.plain)
            .menuIndicator(.hidden)
            .fixedSize()
            .help("Click to \(line.isHidden ? "show" : "hide"), click and hold to change the color")
            .accessibilityLabel(line.isHidden ? "Show on the graph" : "Hide on the graph")
        } else if model.message(of: line.id) != nil {
            Image(systemName: "exclamationmark.triangle").foregroundStyle(.secondary).accessibilityHidden(true)
        }
    }

    private var colors: some View {
        Picker("Color", selection: Binding(get: { line.color ?? 0 }, set: { model.setColor($0, of: line.id) })) {
            ForEach(CurveColor.all.indices, id: \.self) { index in
                Label {
                    Text(CurveColor.all[index].name)
                } icon: {
                    Image(nsImage: Self.swatch(CurveColor.all[index].color))
                }
                .tag(index)
            }
        }
        .pickerStyle(.inline)
        .labelsHidden()
    }

    /// Menus show an image's own colors, but not those of a SwiftUI shape.
    private static func swatch(_ color: NSColor) -> NSImage {
        NSImage(size: NSSize(width: 12, height: 12), flipped: false) { rect in
            color.setFill()
            NSBezierPath(ovalIn: rect).fill()
            return true
        }
    }

    // MARK: Behind and below it

    private func answerButton(_ answer: String) -> some View {
        Button {
            pasteboard.clearContents()
            pasteboard.setString(answer, forType: .string)
            isCopied = true
            Task {
                try? await Task.sleep(for: .seconds(1.2))
                isCopied = false
            }
        } label: {
            Text(isCopied ? "Copied" : answer)
                .font(.system(size: 15, weight: .medium).monospacedDigit())
                .foregroundStyle(isCopied ? Color.secondary : .accentColor)
                .lineLimit(1)
        }
        .buttonStyle(.plain)
        .layoutPriority(1)
        .help("Click to copy")
        .accessibilityLabel("Answer \(answer)")
        .accessibilityHint("Copies it")
    }

    private func problem(_ message: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(message).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            let names = model.missingNames(of: line.id)
            if !names.isEmpty {
                Button(names.count == 1 ? "Add Slider for \(names[0])" : "Add Sliders for \(names.formatted(.list(type: .and)))") {
                    model.defineMissing(for: line.id)
                }
                .controlSize(.small)
            }
        }
    }
}

/// Below a line such as `a = 2`: play, the ends and the step, which can be edited, and the slider.
private struct LineSlider: View {
    let line: UUID
    let name: String
    let value: Double
    let range: SliderRange
    let model: CalculatorModel

    private var variable: String { name.split(separator: "=").first.map { $0.trimmingCharacters(in: .whitespaces) } ?? "" }

    var body: some View {
        HStack(spacing: 6) {
            Button { model.togglePlaying(line) } label: {
                Image(systemName: model.isPlaying(line) ? "pause.fill" : "play.fill").frame(width: 14)
            }
            .buttonStyle(.borderless)
            .help(model.isPlaying(line) ? "Stop" : "Play")
            .accessibilityLabel(model.isPlaying(line) ? "Stop \(variable)" : "Play \(variable)")
            SliderNumber(label: "Lowest \(variable)", value: range.minimum, model: model) { model.setSliderMinimum($0, of: line) }
            Slider(value: Binding(get: { value }, set: { model.slide(line, to: $0) }), in: range.minimum...range.maximum)
                .controlSize(.small)
                .accessibilityLabel(variable)
                .accessibilityValue(NumberText.string(value, decimals: 10))
            SliderNumber(label: "Highest \(variable)", value: range.maximum, model: model) { model.setSliderMaximum($0, of: line) }
            Text("step").font(.caption).foregroundStyle(.secondary)
            SliderNumber(label: "Step of \(variable)", value: range.step, model: model) { model.setSliderStep($0, of: line) }
        }
    }
}

/// A small number that can be edited in place. What can't be used is put back.
private struct SliderNumber: View {
    let label: String
    let value: Double
    let model: CalculatorModel
    let change: (Double) -> Void

    @State private var text = ""
    @FocusState private var isFocused: Bool

    private var shown: String { NumberText.string(value, decimals: 10) }

    var body: some View {
        TextField(label, text: $text)
            .textFieldStyle(.plain)
            .font(.caption.monospacedDigit())
            .multilineTextAlignment(.center)
            .frame(width: 34)
            .padding(.vertical, 2)
            .background(.quaternary.opacity(isFocused ? 1 : 0.5), in: .rect(cornerRadius: 4))
            .focused($isFocused)
            .onSubmit { isFocused = false }
            .onAppear { text = shown }
            .onChange(of: value) { text = shown }
            .onChange(of: isFocused) { _, isFocused in
                guard !isFocused else { return }
                if let number = model.number(from: text) { change(number) }
                text = shown
            }
            .help(label)
            .accessibilityLabel(label)
    }
}
