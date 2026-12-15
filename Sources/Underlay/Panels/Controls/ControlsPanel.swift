import AppKit
import Network
import SwiftUI
import UnderlayCore

/// Wi-Fi, Bluetooth, sound, the displays and more of System Settings, changed here, with links for the rest.
final class ControlsPanel: PanelContent {
    static let isBuilt = true

    let view: NSView
    var takesLetters: Bool { false }
    private let model: ControlsModel
    private var timer: Timer?

    init(context: PanelContext) {
        let isDemo = context.isDemo
        model = ControlsModel(engine: isDemo ? DemoControlsEngine() : MacControlsEngine(),
                              routes: isDemo ? .inMemory() : ControlRouteHealth(defaults: .standard)) { page in
            if isDemo { print("Demo: would open \(page.url)") } else { NSWorkspace.shared.open(page.url) }
        }
        let hosting = NSHostingView(rootView: ControlsView(model: model, overlay: context.overlay))
        hosting.sizingOptions = []
        view = hosting
    }

    /// Read again while in view: the volume keys, Control Center and System Settings change the same things.
    func didShow() {
        model.refresh()
        timer = Timer.scheduledTimer(withTimeInterval: 3, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.model.refresh() }
        }
    }

    func didHide() {
        timer?.invalidate()
        timer = nil
    }

    var runningWork: String? { model.keepsAwake ? "Keep Awake is on in the Controls tab." : nil }

    func shutDown() {
        didHide()
        model.shutDown()
    }
}

/// Whether the Mac reaches the internet, for the tabs that need it.
@MainActor @Observable
final class Connectivity {
    static let shared = Connectivity()

    private(set) var isOnline = true
    private let monitor = NWPathMonitor()

    private init() {
        monitor.pathUpdateHandler = { path in
            let isOnline = path.status == .satisfied
            Task { @MainActor in Connectivity.shared.isOnline = isOnline }
        }
        monitor.start(queue: DispatchQueue(label: "Underlay.connectivity"))
    }
}

/// At the bottom of a tab that needs the internet, while there is none: Wi-Fi, and the way to Controls.
struct OfflineCard: View {
    let overlay: OverlayState
    let isDemo: Bool
    let show: (PanelID) -> Void
    var connectivity = Connectivity.shared
    @State private var wifi: Bool?

    var body: some View {
        Group {
            if !connectivity.isOnline, overlay.isInteractive, overlay.panel.needsInternet {
                HStack(spacing: 12) {
                    Image(systemName: wifi == false ? "wifi.slash" : "wifi.exclamationmark")
                        .font(.system(size: 15, weight: .semibold)).foregroundStyle(PanelID.controls.tint)
                    VStack(alignment: .leading, spacing: 1) {
                        Text("You're offline").fontWeight(.semibold)
                        Text(wifi == false ? "Wi-Fi is off. \(overlay.panel.title) needs the internet." : "\(overlay.panel.title) needs the internet.")
                            .font(.callout).foregroundStyle(.secondary)
                    }
                    if wifi == false {
                        Button("Turn On Wi-Fi", action: turnOnWiFi).buttonStyle(.borderedProminent).tint(PanelID.controls.tint)
                    }
                    if overlay.panels.contains(.controls) { Button("Controls") { show(.controls) } }
                }
                .padding(.horizontal, 16).padding(.vertical, 10)
                .background(.regularMaterial, in: .capsule)
                .glassCard(30)
                .transition(.move(edge: .bottom).combined(with: .opacity))
                .onAppear(perform: readWiFi)
            }
        }
        .animation(.smooth(duration: 0.3), value: connectivity.isOnline)
    }

    /// The demo leaves the Mac's Wi-Fi alone.
    private func readWiFi() { wifi = isDemo ? true : MacControlsEngine().wifi() }

    private func turnOnWiFi() {
        guard !isDemo else { return }
        try? MacControlsEngine().setWiFi(true)
        readWiFi()
    }
}
