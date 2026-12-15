import AppKit
import SwiftUI
import UnderlayCore

/// The calls that Phone and FaceTime remember on this Mac. Those apps also make the calls.
final class CallsPanel: PanelContent {
    static let isBuilt = true

    let view: NSView
    private let model: CallsModel
    private let contacts: ContactsBook
    private let search = CallsSearch()

    init(context: PanelContext) {
        contacts = ContactsBook.shared(isDemo: context.isDemo)
        let source: any CallsSource = context.isDemo ? DemoCalls(now: .now) : CallsFile()
        model = CallsModel(source: source) { url, title, kind in
            // The demo calls nobody.
            guard !context.isDemo else { return true }
            guard NSWorkspace.shared.open(url) else { return false }
            CallMonitor.shared.follow(title, kind, stage: .init(stepBack: context.stepBack, comeBack: { context.show(.calls) },
                                                                isWatching: { context.overlay.isInteractive && context.overlay.panel == .calls }))
            return true
        }
        let hosting = NSHostingView(rootView: CallsView(model: model, contacts: contacts, search: search, context: context))
        hosting.sizingOptions = []
        view = hosting
    }

    func focus() { search.focusCount += 1 }

    func didShow() {
        contacts.refresh()
        model.run()
    }

    func didHide() { model.stop() }
    func shutDown() {
        model.stop()
        CallMonitor.shared.shutDown()
    }

    /// Calls ring whichever tab is open, so the alert is watched while the tab is turned on.
    static func follow(isOn: Bool, context: PanelContext) {
        CallAlertWatch.shared.run(isOn && !context.isDemo)
    }

    static func settingsView(context: PanelContext) -> AnyView? { AnyView(CallsSettingsView(monitor: .shared, isDemo: context.isDemo)) }
}

/// Goes up to put the keyboard into the search field.
@MainActor @Observable
final class CallsSearch { var focusCount = 0 }

/// Settings → Panels → Calls.
private struct CallsSettingsView: View {
    @Bindable var monitor: CallMonitor
    let isDemo: Bool
    @State private var isAllowed = true

    var body: some View {
        Section {
            Toggle("Show FaceTime video in the Calls tab", isOn: Binding(get: { monitor.showsVideo }, set: { if $0 { monitor.turnOnVideo() } else { monitor.showsVideo = false } }))
                .disabled(isDemo)
            if monitor.showsVideo, !isAllowed {
                Label("Turn on Underlay under Screen & System Audio Recording and under Accessibility in System Settings → Privacy & Security, then reopen Underlay.", systemImage: "exclamationmark.triangle")
                    .font(.callout)
            }
        } footer: {
            SettingsNote("For video calls you start in Underlay. FaceTime’s window is kept out of view, and its picture is shown in the tab. Underlay looks at no other window, takes no sound and keeps nothing. macOS shows its recording sign in the menu bar meanwhile.")
        }
        .task {
            while !Task.isCancelled {
                isAllowed = monitor.canShowVideo
                try? await Task.sleep(for: .seconds(1))
            }
        }
    }
}
