import AppKit
import SwiftUI
import UnderlayCore

/// Lines with math on the left, their graph on the right.
final class CalculatorPanel: PanelContent {
    static let isBuilt = true

    let view: NSView
    private let model: CalculatorModel
    private let keyboard = LineKeyboard()
    private var observer: (any NSObjectProtocol)?

    init(context: PanelContext) {
        let storage: any CalculatorStorage = context.isDemo ? MemoryCalculatorStorage() : DefaultsCalculatorStorage()
        let model = CalculatorModel(storage: storage, settings: CalculatorSettings(defaults: .standard))
        self.model = model
        let content = CalculatorView(model: model, keyboard: keyboard, overlay: context.overlay,
                                     pasteboard: context.isDemo ? .withUniqueName() : .general)
        let host = NSHostingView(rootView: content)
        host.sizingOptions = []
        view = host
        observer = NotificationCenter.default.addObserver(forName: UserDefaults.didChangeNotification, object: nil,
                                                          queue: .main) { [weak model] _ in
            MainActor.assumeIsolated { model?.use(CalculatorSettings(defaults: .standard)) }
        }
    }

    func focus() {
        model.isListShown = true
        keyboard.focus(model.lines.last!.id)
    }

    func handleKey(_ event: NSEvent) -> Bool {
        let modifiers = event.modifierFlags.intersection([.command, .control, .option])
        if modifiers == .command, event.charactersIgnoringModifiers == "z", model.lastDeleted != nil {
            model.undoDelete()
            return true
        }
        guard modifiers.isEmpty, let text = event.characters, text.count == 1, let character = text.first,
              character.isLetter || character.isNumber || "(-.|".contains(character) else { return false }
        model.isListShown = true
        keyboard.focus(model.startLine(with: text))
        return true
    }

    func didHide() {
        model.stopPlaying()
        model.save()
    }

    func shutDown() {
        if let observer { NotificationCenter.default.removeObserver(observer) }
        observer = nil
        model.stopPlaying()
        model.save()
    }

    static func settingsView(context: PanelContext) -> AnyView? { AnyView(CalculatorSettingsView()) }
}

private extension CalculatorModel {
    func use(_ settings: CalculatorSettings) {
        if angle != settings.angle { angle = settings.angle }
        if decimals != settings.decimals { decimals = settings.decimals }
    }
}

private struct CalculatorSettingsView: View {
    @AppStorage(CalculatorSettings.angleKey) private var angle = AngleUnit.radians
    @AppStorage(CalculatorSettings.decimalsKey) private var decimals = CalculatorSettings().decimals

    var body: some View {
        Section {
            Picker("Angles", selection: $angle) {
                Text("Radians").tag(AngleUnit.radians)
                Text("Degrees").tag(AngleUnit.degrees)
            }
            Picker("Decimals", selection: $decimals) {
                ForEach(CalculatorSettings.decimalsRange, id: \.self) { Text("\($0)").tag($0) }
            }
        } footer: {
            SettingsNote("For answers and for the graph.")
        }
    }
}

/// The colors a curve can have. They adapt to light and dark.
enum CurveColor {
    static let all: [(name: String, color: NSColor)] = [
        ("Blue", .systemBlue), ("Red", .systemRed), ("Green", .systemGreen), ("Orange", .systemOrange),
        ("Purple", .systemPurple), ("Teal", .systemTeal), ("Pink", .systemPink), ("Brown", .systemBrown),
    ]

    static subscript(_ index: Int) -> NSColor { all[index % all.count].color }
}
