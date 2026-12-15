import AppKit
import CoreAudio
import SwiftUI
import UnderlayCore

struct ControlsView: View {
    let model: ControlsModel
    let overlay: OverlayState

    private let tint = PanelID.controls.tint

    var body: some View {
        VStack(spacing: 0) {
            PanelHeader(title: PanelID.controls.title, overlay: overlay) {
                Button("System Settings") { model.openPage(.system) }.help("Open System Settings")
            }
            if let problem = model.problem { problemBar(problem) }
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    switches
                    // Two columns that each stack, so that a short card leaves no hole; one in a narrow window.
                    ViewThatFits(in: .horizontal) {
                        HStack(alignment: .top, spacing: 14) {
                            VStack(spacing: 14) { leftCards }.frame(minWidth: 340)
                            VStack(spacing: 14) { rightCards }.frame(minWidth: 340)
                        }
                        VStack(spacing: 14) {
                            leftCards
                            rightCards
                        }
                    }
                    lockedCard
                }
                .padding(.horizontal, 18)
                .padding(.vertical, 12)
                .inColumn()
            }
        }
        .toggleStyle(TrailingSwitch())
        .labeledContentStyle(TrailingContent())
        .controlSize(.small)
    }

    @ViewBuilder private var leftCards: some View {
        displayCard
        powerCard
        cornersCard
        screenshotsCard
    }

    @ViewBuilder private var rightCards: some View {
        soundCard
        dockCard
        finderCard
        pointerCard
    }

    private func problemBar(_ problem: (text: String, page: SettingsPage?)) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.yellow)
            Text(problem.text).font(.callout).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 8)
            if let page = problem.page { Button("Open \(page.title)") { model.openPage(page) } }
            Button(action: model.dismissProblem) { Image(systemName: "xmark") }.buttonStyle(.borderless).help("Dismiss").accessibilityLabel("Dismiss")
        }
        .padding(.horizontal, 18).padding(.vertical, 7)
        .background(.yellow.opacity(0.12))
    }

    // MARK: Switches, as in Control Center

    private var switches: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 140), spacing: 10)], spacing: 10) {
            if let wifi = model.wifi {
                SwitchTile(title: "Wi-Fi", symbol: wifi ? "wifi" : "wifi.slash", isOn: wifi, state: wifi ? "On" : "Off", tint: tint, action: model.toggleWiFi)
                    .contextMenu { Button("Wi-Fi Settings…") { model.openPage(.wifi) } }
            }
            SwitchTile(title: "Bluetooth", symbol: nil, isOn: model.bluetooth ?? false, state: bluetoothState, tint: tint, isLink: bluetoothIsLink,
                       action: model.toggleBluetooth)
                .contextMenu { Button("Bluetooth Settings…") { model.openPage(.bluetooth) } }
                .help(bluetoothIsLink ? "This version of macOS doesn't let Underlay switch Bluetooth, so this opens System Settings" : "")
            SwitchTile(title: "Dark Mode", symbol: "circle.lefthalf.filled", isOn: model.isDark, state: model.isDark ? "On" : "Off", tint: tint, action: model.toggleDark)
            if let nightShift = model.nightShift, !model.broken.contains(.nightShift) {
                SwitchTile(title: "Night Shift", symbol: "sun.horizon", isOn: nightShift, state: nightShift ? "On until morning" : "Off", tint: .orange, action: model.toggleNightShift)
            } else if model.hasBuiltInDisplay {
                SwitchTile(title: "Night Shift", symbol: "sun.horizon", isOn: false, state: "Settings", tint: .orange, isLink: true, action: model.toggleNightShift)
                    .help("This version of macOS doesn't let Underlay switch Night Shift, so this opens System Settings → Displays")
            }
            SwitchTile(title: "Keep Awake", symbol: "cup.and.saucer", isOn: model.keepsAwake, state: model.keepsAwake ? "Display stays on" : "Off", tint: tint, action: model.toggleAwake)
                .help("Keeps the display from sleeping until you turn it off or quit Underlay")
            SwitchTile(title: "Focus", symbol: "moon.fill", isOn: false, state: "Settings", tint: .indigo, isLink: true) { model.openPage(.focus) }
                .help("macOS lets only Control Center and System Settings turn a Focus on")
        }
    }

    private var bluetoothIsLink: Bool { model.bluetoothAccess == .allowedAlways && (model.bluetooth == nil || model.broken.contains(.bluetooth)) }

    private var bluetoothState: String {
        switch model.bluetoothAccess {
        case .notDetermined: "Click to allow"
        case .allowedAlways: bluetoothIsLink ? "Settings" : model.bluetooth == true ? "On" : "Off"
        default: "Not allowed"
        }
    }

    // MARK: Display and sound

    private var displayCard: some View {
        ControlsCard(title: "Display", symbol: "sun.max", tint: tint) {
            if let brightness = model.brightness, !model.broken.contains(.brightness) {
                SliderRow(low: "sun.min", high: "sun.max", value: brightness) { model.setBrightness($0) }
                    .accessibilityLabel("Brightness")
            } else if model.hasBuiltInDisplay {
                LabeledContent("Brightness") {
                    HStack(spacing: 4) {
                        Button { model.stepBrightness(up: false) } label: { Image(systemName: "sun.min").frame(width: 22) }
                            .help("Darker").accessibilityLabel("Darker")
                        Button { model.stepBrightness(up: true) } label: { Image(systemName: "sun.max").frame(width: 22) }
                            .help("Brighter").accessibilityLabel("Brighter")
                    }
                }
            }
            ForEach(model.screens) { screen in
                LabeledContent(model.screens.count > 1 ? screen.name : "Looks like") {
                    Picker(screen.name, selection: Binding(get: { screen.current.title }, set: { title in
                        if let mode = screen.choices.first(where: { $0.title == title }) { model.setMode(mode, of: screen) }
                    })) {
                        ForEach(screen.choices, id: \.title) { Text($0.title).tag($0.title) }
                        if !screen.choices.contains(where: { $0.title == screen.current.title }) { Text(screen.current.title).tag(screen.current.title) }
                    }
                    .labelsHidden().fixedSize()
                }
            }
            if let trial = model.trial {
                TimelineView(.periodic(from: .now, by: 1)) { context in
                    HStack {
                        Text("Keep this size? It goes back in \(max(Int(trial.until.timeIntervalSince(context.date).rounded()), 0)) s.").font(.callout)
                        Spacer()
                        Button("Go Back", action: model.revertMode)
                        Button("Keep", action: model.keepMode).keyboardShortcut(.defaultAction)
                    }
                }
            }
            if !model.hasBuiltInDisplay {
                Note("Brightness of a separate display is on the display's own buttons.")
            }
        }
    }

    private var soundCard: some View {
        ControlsCard(title: "Sound", symbol: "speaker.wave.2", tint: tint) {
            if let volume = model.volume {
                HStack(spacing: 8) {
                    Button { model.setMuted(!model.isMuted) } label: {
                        Image(systemName: model.isMuted ? "speaker.slash.fill" : "speaker.fill").frame(width: 18)
                    }
                    .buttonStyle(.borderless).help(model.isMuted ? "Unmute" : "Mute").accessibilityLabel(model.isMuted ? "Unmute" : "Mute")
                    Slider(value: Binding(get: { model.isMuted ? 0 : volume }, set: { model.setVolume($0) }), in: 0...1).accessibilityLabel("Volume")
                    Image(systemName: "speaker.wave.3.fill").foregroundStyle(.secondary)
                }
            }
            devicePicker("Output", devices: model.outputs, current: model.output, output: true)
            devicePicker("Input", devices: model.inputs, current: model.input, output: false)
        }
    }

    private func devicePicker(_ title: String, devices: [SoundDevice], current: AudioDeviceID?, output: Bool) -> some View {
        LabeledContent(title) {
            Picker(title, selection: Binding(get: { current ?? 0 }, set: { model.setDevice($0, output: output) })) {
                ForEach(devices) { Text($0.name).tag($0.id) }
            }
            .labelsHidden().frame(maxWidth: 230)
        }
    }

    private var powerCard: some View {
        ControlsCard(title: "Batteries and storage", symbol: "battery.75percent", tint: tint) {
            if let battery = model.battery {
                Meter(title: "This Mac", detail: [battery.percent.formatted(.percent), battery.detail].joined(separator: ", "), fraction: Double(battery.percent) / 100,
                      color: battery.percent <= 20 && !battery.isOnPower ? .red : battery.isCharging ? .green : tint, symbol: battery.isCharging ? "bolt.fill" : "battery.75percent")
            }
            ForEach(model.devices) { device in
                Meter(title: device.name, detail: device.parts.map { [$0.name, "\($0.percent)%"].compactMap(\.self).joined(separator: " ") }.joined(separator: ", "),
                      fraction: Double(device.lowest) / 100, color: device.lowest <= 20 ? .red : tint, symbol: device.symbolName)
            }
            if model.devices.isEmpty {
                Note("AirPods and a Magic Mouse, Keyboard or Trackpad show their battery here while they're connected.")
            }
            if let storage = model.storage {
                Meter(title: "Startup disk", detail: storage.detail, fraction: storage.usedFraction, color: storage.usedFraction > 0.9 ? .red : tint, symbol: "internaldrive")
            }
        }
    }

    // MARK: Desktop and Dock

    private var dockCard: some View {
        ControlsCard(title: "Dock", symbol: "dock.rectangle", tint: tint) {
            HStack(spacing: 8) {
                Image(systemName: "dock.rectangle").font(.caption).foregroundStyle(.secondary)
                // Sent when the slider is let go: each change goes through System Events.
                DockSizeSlider(size: model.dock.size) { size in model.setDock { $0.size = size } }
                Image(systemName: "dock.rectangle").font(.title3).foregroundStyle(.secondary)
            }
            Toggle("Magnification", isOn: Binding(get: { model.dock.magnifies }, set: { value in model.setDock { $0.magnifies = value } }))
            Toggle("Hide and show automatically", isOn: Binding(get: { model.dock.hides }, set: { value in model.setDock { $0.hides = value } }))
            LabeledContent("Position") {
                Picker("Position", selection: Binding(get: { model.dock.edge }, set: { value in model.setDock { $0.edge = value } })) {
                    ForEach(DockOptions.Edge.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented).labelsHidden().fixedSize()
            }
            LabeledContent("Minimize with") {
                Picker("Minimize with", selection: Binding(get: { model.dock.effect }, set: { value in model.setDock { $0.effect = value } })) {
                    ForEach(DockOptions.Effect.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented).labelsHidden().fixedSize()
            }
            Note("The first change asks to let Underlay control System Events, which changes the Dock at once.")
        }
    }

    private var cornersCard: some View {
        ControlsCard(title: "Hot corners", symbol: "rectangle.dashed", tint: tint) {
            HotCornersScreen(corners: model.corners, tint: tint, set: model.setCorner)
                .frame(maxWidth: .infinity)
            Note("The Dock restarts for a moment to take them up.")
        }
    }

    private var finderCard: some View {
        ControlsCard(title: "Finder", symbol: "folder", tint: tint) {
            Toggle("Show hidden files", isOn: Binding(get: { model.finder.showsHiddenFiles }, set: { value in model.setFinder { $0.showsHiddenFiles = value } }))
            Toggle("Show all filename extensions", isOn: Binding(get: { model.finder.showsExtensions }, set: { value in model.setFinder { $0.showsExtensions = value } }))
            Toggle("Show path bar", isOn: Binding(get: { model.finder.showsPathBar }, set: { value in model.setFinder { $0.showsPathBar = value } }))
            Toggle("Show status bar", isOn: Binding(get: { model.finder.showsStatusBar }, set: { value in model.setFinder { $0.showsStatusBar = value } }))
            if model.finderNeedsRestart {
                HStack {
                    Text("Finder shows this once it starts again.").font(.callout).foregroundStyle(.secondary)
                    Spacer()
                    Button("Restart Finder", action: model.restartFinder)
                }
            }
        }
    }

    private var screenshotsCard: some View {
        ControlsCard(title: "Screenshots", symbol: "camera.viewfinder", tint: tint) {
            LabeledContent("Save to") {
                HStack(spacing: 6) {
                    Text(model.screenshots.folder.map { ($0 as NSString).lastPathComponent } ?? "Desktop").lineLimit(1).truncationMode(.middle)
                        .help(model.screenshots.folder ?? "Desktop")
                    Button("Choose…", action: chooseScreenshotFolder)
                }
            }
            LabeledContent("Format") {
                Picker("Format", selection: Binding(get: { model.screenshots.format }, set: { value in model.setScreenshots { $0.format = value } })) {
                    ForEach(ScreenshotOptions.Format.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented).labelsHidden().fixedSize()
            }
            Toggle("Show a thumbnail after taking one", isOn: Binding(get: { model.screenshots.showsThumbnail }, set: { value in model.setScreenshots { $0.showsThumbnail = value } }))
            Toggle("Shadow around windows", isOn: Binding(get: { model.screenshots.hasShadow }, set: { value in model.setScreenshots { $0.hasShadow = value } }))
        }
    }

    private func chooseScreenshotFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.prompt = "Save Screenshots Here"
        if let folder = model.screenshots.folder { panel.directoryURL = URL(fileURLWithPath: folder) }
        guard panel.runModal() == .OK, let url = panel.url else { return }
        model.setScreenshots { $0.folder = url.path(percentEncoded: false) }
    }

    private var pointerCard: some View {
        ControlsCard(title: "Keyboard and trackpad", symbol: "keyboard", tint: tint) {
            StepRow(title: "Key repeat", low: "Slow", high: "Fast", step: model.pointer.repeatRate, count: KeyRepeat.rates.count) { value in
                model.setPointer { $0.repeatRate = value }
            }
            StepRow(title: "Delay until repeat", low: "Long", high: "Short", step: model.pointer.repeatDelay, count: KeyRepeat.delays.count) { value in
                model.setPointer { $0.repeatDelay = value }
            }
            Toggle("Tap to click", isOn: Binding(get: { model.pointer.tapToClick }, set: { value in model.setPointer { $0.tapToClick = value } }))
            Toggle("Natural scrolling", isOn: Binding(get: { model.pointer.naturalScrolling }, set: { value in model.setPointer { $0.naturalScrolling = value } }))
            StepRow(title: "Tracking speed", low: "Slow", high: "Fast", step: Int((model.pointer.trackingSpeed * 3).rounded()), count: 10) { value in
                model.setPointer { $0.trackingSpeed = Double(value) / 3 }
            }
            Note("macOS reads these when you log in: they take effect after you log out and back in.")
        }
    }

    // MARK: What only System Settings may change

    private var lockedCard: some View {
        ControlsCard(title: "Only in System Settings", symbol: "lock", tint: tint) {
            Note("macOS keeps these to itself, so no other app can change them: security, privacy, accounts and updates. Each opens its page.")
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 170), spacing: 8)], spacing: 8) {
                ForEach(SettingsPage.lockedAway) { page in
                    Button { model.openPage(page) } label: {
                        HStack(spacing: 8) {
                            Image(systemName: page.symbolName).foregroundStyle(tint).frame(width: 18)
                            Text(page.title).lineLimit(1)
                            Spacer(minLength: 0)
                            Image(systemName: "arrow.up.forward").font(.caption).foregroundStyle(.tertiary)
                        }
                        .padding(.horizontal, 10).padding(.vertical, 7)
                        .background(.primary.opacity(0.05), in: .rect(cornerRadius: 8))
                        .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }
}


// MARK: Parts

/// A switch as Control Center draws one: a round icon that fills with color when on.
private struct SwitchTile: View {
    let title: String
    /// nil for Bluetooth, whose sign macOS keeps out of its symbols.
    let symbol: String?
    let isOn: Bool
    let state: String
    let tint: Color
    var isLink = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 9) {
                Group {
                    if let symbol { Image(systemName: symbol) } else { BluetoothRune().stroke(style: StrokeStyle(lineWidth: 1.8, lineCap: .round, lineJoin: .round)).frame(width: 10, height: 16) }
                }
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(isOn ? AnyShapeStyle(.white) : AnyShapeStyle(.primary))
                    .frame(width: 30, height: 30)
                    .background(Circle().fill(isOn ? AnyShapeStyle(tint) : AnyShapeStyle(.primary.opacity(0.1))))
                VStack(alignment: .leading, spacing: 1) {
                    Text(title).font(.system(size: 13, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.85)
                    Text(state).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer(minLength: 0)
                if isLink { Image(systemName: "arrow.up.forward").font(.caption).foregroundStyle(.tertiary) }
            }
            .padding(.horizontal, 10).padding(.vertical, 10)
            .glassCard(14)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .accessibilityValue(state)
    }
}

private struct ControlsCard<Content: View>: View {
    let title: String
    let symbol: String
    let tint: Color
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label(title, systemImage: symbol)
                .font(.system(size: 14, weight: .semibold, design: .rounded))
                .labelStyle(TintedIcon(tint: tint))
            content
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassCard(16)
    }

    private struct TintedIcon: LabelStyle {
        let tint: Color
        func makeBody(configuration: Configuration) -> some View {
            HStack(spacing: 7) {
                configuration.icon.foregroundStyle(tint)
                configuration.title
            }
        }
    }
}

private struct Note: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View { Text(text).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true) }
}

private struct SliderRow: View {
    let low: String
    let high: String
    let value: Double
    let set: (Double) -> Void

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: low).foregroundStyle(.secondary).frame(width: 18)
            Slider(value: Binding(get: { value }, set: set), in: 0...1)
            Image(systemName: high).foregroundStyle(.secondary)
        }
    }
}

/// A slider in steps, named at both ends.
private struct StepRow: View {
    let title: String
    let low: String
    let high: String
    let step: Int
    let count: Int
    let set: (Int) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
            HStack(spacing: 8) {
                Text(low).font(.caption).foregroundStyle(.secondary)
                Slider(value: Binding(get: { Double(step) }, set: { set(Int($0.rounded())) }), in: 0...Double(count - 1), step: 1)
                    .accessibilityLabel(title)
                Text(high).font(.caption).foregroundStyle(.secondary)
            }
        }
    }
}

/// Moves freely, and tells the Dock only when let go.
private struct DockSizeSlider: View {
    let size: Double
    let set: (Double) -> Void
    @State private var dragging: Double?

    var body: some View {
        Slider(value: Binding(get: { dragging ?? size }, set: { dragging = $0 }), in: DockOptions.sizes) { isEditing in
            if !isEditing, let dragging {
                set(dragging)
                self.dragging = nil
            }
        }
        .accessibilityLabel("Dock size")
    }
}

private struct Meter: View {
    let title: String
    let detail: String
    let fraction: Double
    let color: Color
    let symbol: String

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 6) {
                Image(systemName: symbol).foregroundStyle(color)
                Text(title).fontWeight(.semibold).monospacedDigit().lineLimit(1)
                Spacer()
                Text(detail).font(.callout).foregroundStyle(.secondary)
            }
            GeometryReader { space in
                Capsule().fill(.primary.opacity(0.1))
                    .overlay(alignment: .leading) { Capsule().fill(color).frame(width: max(space.size.width * fraction, 6)) }
            }
            .frame(height: 6)
        }
        .accessibilityElement(children: .combine)
    }
}

/// A small screen with a menu in each corner, where the pointer would go.
private struct HotCornersScreen: View {
    let corners: [ScreenCorner: HotCornerAction]
    let tint: Color
    let set: (ScreenCorner, HotCornerAction) -> Void

    var body: some View {
        let screen = RoundedRectangle(cornerRadius: 10, style: .continuous)
        screen.fill(.primary.opacity(0.05))
            .overlay(alignment: .top) { Rectangle().fill(.primary.opacity(0.08)).frame(height: 10).clipShape(UnevenRoundedRectangle(topLeadingRadius: 10, topTrailingRadius: 10)) }
            .overlay(screen.strokeBorder(.primary.opacity(0.18)))
            .frame(height: 150)
            .overlay(alignment: .topLeading) { menu(.topLeft).padding(.top, 16).padding(.leading, 8) }
            .overlay(alignment: .topTrailing) { menu(.topRight).padding(.top, 16).padding(.trailing, 8) }
            .overlay(alignment: .bottomLeading) { menu(.bottomLeft).padding(8) }
            .overlay(alignment: .bottomTrailing) { menu(.bottomRight).padding(8) }
    }

    private func menu(_ corner: ScreenCorner) -> some View {
        let action = corners[corner] ?? .none
        return Menu {
            ForEach(HotCornerAction.allCases) { choice in
                Button { set(corner, choice) } label: {
                    if choice == action { Label(choice.title, systemImage: "checkmark") } else { Text(choice.title) }
                }
            }
        } label: {
            Text(action == .none ? "—" : action.title)
                .font(.caption.weight(action == .none ? .regular : .semibold))
                .foregroundStyle(action == .none ? AnyShapeStyle(.secondary) : AnyShapeStyle(tint))
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .padding(.horizontal, 8).padding(.vertical, 4)
        .background(.background.opacity(0.6), in: .capsule)
        .help("\(corner.title) corner")
        .accessibilityLabel("\(corner.title) corner, \(action.title)")
    }
}

/// The Bluetooth rune.
private struct BluetoothRune: Shape {
    func path(in rect: CGRect) -> Path {
        func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: rect.minX + rect.width * x, y: rect.minY + rect.height * y) }
        var path = Path()
        path.move(to: point(0, 0.27))
        path.addLine(to: point(1, 0.72))
        path.addLine(to: point(0.5, 1))
        path.addLine(to: point(0.5, 0))
        path.addLine(to: point(1, 0.28))
        path.addLine(to: point(0, 0.73))
        return path
    }
}

/// A row of a settings list: the name at the left, the switch at the right.
private struct TrailingSwitch: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack {
            configuration.label
            Spacer(minLength: 8)
            Toggle("", isOn: configuration.$isOn).labelsHidden().toggleStyle(.switch)
        }
    }
}

private struct TrailingContent: LabeledContentStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack {
            configuration.label
            Spacer(minLength: 8)
            configuration.content
        }
    }
}
