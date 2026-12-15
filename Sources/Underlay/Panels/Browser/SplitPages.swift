import AppKit
import SwiftUI

/// Two tabs side by side, with a divider to drag between them. The side last clicked is the active one: the address field and the
/// buttons act on it, and it has a faint outline. Too narrow for two sides of 320 pt, only the active side is shown.
struct SplitPages: View {
    let model: BrowserModel
    let first: BrowserTab
    let second: BrowserTab
    /// No outline in Translucent, where nothing takes clicks.
    let isInteractive: Bool

    static let narrowest: CGFloat = 320
    static let gap: CGFloat = 7

    var body: some View {
        GeometryReader { space in
            let usable = space.size.width - Self.gap
            if usable < Self.narrowest * 2 {
                BrowserPageContent(model: model, tab: model.selected === second ? second : first)
            } else {
                let left = min(max(usable * model.divider, Self.narrowest), usable - Self.narrowest)
                HStack(spacing: 0) {
                    side(first).frame(width: left)
                    divider(usable: usable)
                    side(second)
                }
                .coordinateSpace(.named(Self.space))
            }
        }
    }

    private static let space = "split"

    private func side(_ tab: BrowserTab) -> some View {
        BrowserPageContent(model: model, tab: tab)
            .background(ClickWatcher { model.select(tab) })
            .overlay {
                if isInteractive, tab === model.selected {
                    RoundedRectangle(cornerRadius: 4).strokeBorder(Color.accentColor.opacity(0.6), lineWidth: 2).allowsHitTesting(false)
                }
            }
            .accessibilityElement(children: .contain)
            .accessibilityLabel(tab === first ? "Left page" : "Right page")
    }

    private func divider(usable: CGFloat) -> some View {
        Rectangle().fill(.primary.opacity(0.15)).frame(width: 1)
            .frame(width: Self.gap)
            .frame(maxHeight: .infinity)
            .contentShape(.rect)
            .onHover { inside in if inside { NSCursor.resizeLeftRight.push() } else { NSCursor.pop() } }
            .gesture(DragGesture(minimumDistance: 1, coordinateSpace: .named(Self.space)).onChanged { value in
                let left = min(max(value.location.x - Self.gap / 2, Self.narrowest), usable - Self.narrowest)
                model.divider = Double(left / usable)
            })
            .onTapGesture(count: 2) { model.divider = 0.5 }
            .help("Drag to resize; double-click for half and half")
            .accessibilityElement()
            .accessibilityLabel("Divider")
            .accessibilityAddTraits(.isButton)
            .accessibilityAction(named: "Half and Half") { model.divider = 0.5 }
    }
}

/// What a tab shows: its page, the spinner of a kept tab that hasn't loaded, why it failed, or nothing yet.
struct BrowserPageContent: View {
    let model: BrowserModel
    let tab: BrowserTab?

    var body: some View {
        if let tab, let failure = tab.failure {
            message("The page could not be loaded", failure) { Button("Try Again") { model.reload(tab) }.buttonStyle(.borderedProminent) }
        } else if let page = tab?.page {
            WebPageView(page: page.stack).id(ObjectIdentifier(page))
        } else if tab?.hasAddress == true {
            // A kept tab, which loads once it is seen.
            ProgressView().controlSize(.small).frame(maxWidth: .infinity, maxHeight: .infinity)
                .task { model.loadSelectedIfNeeded() }
        } else {
            message("Nothing is open", "Type an address or what you are looking for, and press Return.") {}
        }
    }

    private func message(_ title: String, _ text: String, @ViewBuilder controls: () -> some View) -> some View {
        VStack(spacing: 14) {
            Image(systemName: "globe").font(.system(size: 34)).foregroundStyle(.secondary).accessibilityHidden(true)
            Text(title).font(.title3.weight(.semibold))
            Text(text).foregroundStyle(.secondary).textSelection(.enabled).frame(maxWidth: 440).fixedSize(horizontal: false, vertical: true)
            controls()
        }
        .multilineTextAlignment(.center)
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// Tells when a click lands in its frame, also on a web page, which keeps the click to itself. It takes no clicks.
private struct ClickWatcher: NSViewRepresentable {
    let action: () -> Void

    func makeNSView(context: Context) -> Watcher { Watcher() }
    func updateNSView(_ view: Watcher, context: Context) { view.action = action }

    final class Watcher: NSView {
        var action: () -> Void = {}
        private var monitor: Any?

        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if let monitor { NSEvent.removeMonitor(monitor) }
            monitor = nil
            guard window != nil else { return }
            monitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] event in
                MainActor.assumeIsolated {
                    if let self, event.window === self.window, !self.isHiddenOrHasHiddenAncestor,
                       self.bounds.contains(self.convert(event.locationInWindow, from: nil)) { self.action() }
                }
                return event
            }
        }

        override func removeFromSuperview() {
            if let monitor { NSEvent.removeMonitor(monitor) }
            monitor = nil
            super.removeFromSuperview()
        }
    }
}
