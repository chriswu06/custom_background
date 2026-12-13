import AppKit
import SwiftUI
import UnderlayCore

/// For use without the keyboard. Types at the cursor.
struct Keypad: View {
    let model: CalculatorModel
    let keyboard: LineKeyboard

    @State private var page = Page.main

    private enum Page: String, CaseIterable, Identifiable {
        case main = "123", functions = "Functions", names = "Names"
        var id: Self { self }
    }

    private struct Key: Hashable {
        let title: String
        let text: String
        var label: String?

        init(_ title: String, _ text: String? = nil, label: String? = nil) {
            self.title = title
            self.text = text ?? title
            self.label = label
        }
    }

    private static let main: [[Key]] = [
        [Key("x"), Key("y"), Key("7"), Key("8"), Key("9"), Key("÷", label: "divided by"), Key("(", label: "open bracket"), Key(")", label: "close bracket")],
        [Key("x²", "^2", label: "squared"), Key("xⁿ", "^", label: "to the power"), Key("4"), Key("5"), Key("6"), Key("×", label: "times"), Key("√", "√(", label: "square root"), Key("|x|", "|", label: "absolute value bar")],
        [Key("π", label: "pi"), Key("e"), Key("1"), Key("2"), Key("3"), Key("−", "-", label: "minus"), Key("%", label: "percent"), Key("!", label: "factorial")],
        [Key("a"), Key("=", " = ", label: "equals"), Key("0"), Key(".", label: "point"), Key(",", ", ", label: "comma"), Key("+", label: "plus"), Key("ans", label: "the answer above"), Key("of", " of ")],
    ]

    private static let functions: [[Key]] = [
        ["sin", "cos", "tan", "asin", "acos", "atan"],
        ["sinh", "cosh", "tanh", "asinh", "acosh", "atanh"],
        ["ln", "log", "exp", "sqrt", "cbrt", "abs"],
        ["round", "floor", "ceil", "min", "max", "mod"],
        ["sec", "csc", "cot", "log_2", "f(x) ="],
    ].map { row in row.map { $0 == "f(x) =" ? Key($0, "f(x) = ") : Key($0, $0 + "(") } }

    /// What the lines define, after the graph's own letters.
    private var names: [[Key]] {
        let keys = [Key("x"), Key("y")] + model.definedNames.map { Key($0.hasSuffix("(") ? String($0.dropLast()) : $0, $0) }
        return stride(from: 0, to: keys.count, by: 6).map { Array(keys[$0..<min($0 + 6, keys.count)]) }
    }

    var body: some View {
        VStack(spacing: 6) {
            HStack(spacing: 4) {
                Picker("Keys", selection: $page) { ForEach(Page.allCases) { Text($0.rawValue).tag($0) } }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .fixedSize()
                Spacer(minLength: 0)
                command("arrow.left", "Left", #selector(NSResponder.moveLeft(_:)))
                command("arrow.right", "Right", #selector(NSResponder.moveRight(_:)))
                command("delete.left", "Delete", #selector(NSResponder.deleteBackward(_:)))
                command("return", "New line", #selector(NSResponder.insertNewline(_:)))
            }
            Group {
                switch page {
                case .main: grid(Self.main)
                case .functions: grid(Self.functions)
                case .names: ScrollView { grid(names) }
                }
            }
            .frame(height: 146, alignment: .top) // the same for every page, so that the tabs stay in place
        }
        .controlSize(.small)
        .padding(8)
    }

    private func grid(_ rows: [[Key]]) -> some View {
        let columns = rows.map(\.count).max() ?? 1
        return Grid(horizontalSpacing: 4, verticalSpacing: 4) {
            ForEach(rows, id: \.self) { row in
                GridRow {
                    ForEach(row, id: \.self) { key in
                        Button { keyboard.type(key.text, in: model) } label: { Text(key.title) }
                            .buttonStyle(KeyStyle(isDigit: key.title.first?.isNumber == true))
                            .accessibilityLabel(key.label ?? key.title)
                    }
                    ForEach(row.count..<columns, id: \.self) { _ in Color.clear.gridCellUnsizedAxes([.horizontal, .vertical]) }
                }
            }
        }
    }

    private func command(_ symbol: String, _ title: String, _ action: Selector) -> some View {
        Button { keyboard.perform(action, in: model) } label: { Image(systemName: symbol).frame(width: 18) }
            .buttonStyle(.borderless)
            .buttonRepeatBehavior(.enabled)
            .help(title)
            .accessibilityLabel(title)
    }
}

private struct KeyStyle: ButtonStyle {
    let isDigit: Bool

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 13, weight: isDigit ? .medium : .regular))
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .frame(maxWidth: .infinity, minHeight: 26, maxHeight: .infinity)
            .background(.primary.opacity(configuration.isPressed ? 0.25 : isDigit ? 0.12 : 0.06), in: .rect(cornerRadius: 5))
            .contentShape(Rectangle())
    }
}
