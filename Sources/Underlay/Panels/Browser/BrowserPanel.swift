import AppKit
import SwiftUI
import UnderlayCore

/// A small browser: one page, with an address field.
final class BrowserPanel: PanelContent {
    static let isBuilt = true

    let view: NSView
    private let model: BrowserModel

    init(context: PanelContext) {
        model = Self.model(context)
        model.context = context
        let hosting = NSHostingView(rootView: BrowserView(model: model, overlay: context.overlay))
        hosting.sizingOptions = []
        view = hosting
    }

    private static func model(_ context: PanelContext) -> BrowserModel { context.isDemo ? .demo : .shared }

    /// Without a page there is only an address to type.
    var isForWriting: Bool { model.page == nil }

    func focus() {
        if let page = model.page?.webView, page.window != nil { view.window?.makeFirstResponder(page) } else { model.focusCount += 1 }
    }

    func shutDown() { model.shutDown() }

    static func settingsView(context: PanelContext) -> AnyView? { AnyView(BrowserSettingsView(model: model(context))) }
}

private struct BrowserView: View {
    @Bindable var model: BrowserModel
    let overlay: OverlayState
    @FocusState private var isInAddress: Bool

    var body: some View {
        VStack(spacing: 0) {
            PanelHeader(title: model.title.isEmpty ? "Browser" : model.title, overlay: overlay)
            controls
            if let notice = model.notice { PanelNoticeRow(text: notice) { model.notice = nil } }
            content
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .onChange(of: model.focusCount) { isInAddress = true }
    }

    private var isShown: Bool { overlay.isInteractive && overlay.panel == .browser }

    private var controls: some View {
        HStack(spacing: 6) {
            button("chevron.left", "Back", key: "[", isOn: model.canGoBack, action: model.goBack)
            button("chevron.right", "Forward", key: "]", isOn: model.canGoForward, action: model.goForward)
            if model.isLoading {
                button("xmark", "Stop", key: ".", isOn: true, action: model.stop)
            } else {
                button("arrow.clockwise", "Reload", key: "r", isOn: model.page != nil, action: model.reload)
            }
            HStack(spacing: 6) {
                Image(systemName: lock.symbol).font(.caption).foregroundStyle(.secondary).help(lock.text).accessibilityLabel(lock.text)
                TextField("Search or type an address", text: $model.typed)
                    .textFieldStyle(.plain)
                    .focused($isInAddress)
                    .onSubmit(model.go)
                    .accessibilityLabel("Address")
            }
            .padding(.horizontal, 10)
            .frame(height: 28)
            .background(.primary.opacity(0.08), in: .rect(cornerRadius: 8))
            .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(isInAddress ? AnyShapeStyle(Color.accentColor) : AnyShapeStyle(.primary.opacity(0.1))))
            .overlay(alignment: .bottomLeading) {
                if model.isLoading {
                    GeometryReader { space in Capsule().fill(Color.accentColor).frame(width: max(8, space.size.width * model.progress), height: 2) }
                        .frame(height: 2).padding(.horizontal, 6).accessibilityHidden(true)
                }
            }
            .onChange(of: isInAddress) {
                model.isTyping = isInAddress
                // The whole address is chosen, so that typing replaces it.
                if isInAddress { Task { NSApp.sendAction(#selector(NSText.selectAll(_:)), to: nil, from: nil) } }
            }
            button("safari", "Open in Browser", isOn: model.url != nil) { if let url = model.url { model.openOutside(url) } }
            // ⌘L, as in other browsers.
            Button("") { isInAddress = true }.keyboardShortcut("l").disabled(!isShown).frame(width: 0, height: 0).opacity(0).accessibilityHidden(true)
        }
        .buttonStyle(.borderless)
        .padding(.horizontal, PanelMetrics.sidePadding)
        .padding(.vertical, 6)
        .opacity(overlay.isInteractive ? 1 : 0)
    }

    private var lock: (symbol: String, text: String) {
        switch model.url?.scheme {
        case "https": ("lock.fill", "The connection is secure")
        case "http": ("desktopcomputer", "This page is from this Mac")
        default: ("magnifyingglass", "Search or address")
        }
    }

    @ViewBuilder private func button(_ symbol: String, _ label: String, key: KeyEquivalent? = nil, isOn: Bool, action: @escaping () -> Void) -> some View {
        let button = Button(action: action) { Image(systemName: symbol).frame(width: 26, height: 26).contentShape(.rect) }
            .disabled(!isOn || !isShown)
            .accessibilityLabel(label)
        if let key { button.keyboardShortcut(key).help("\(label) (⌘\(String(key.character).uppercased()))") } else { button.help(label) }
    }

    @ViewBuilder private var content: some View {
        if let failure = model.failure {
            message("The page could not be loaded", failure) { Button("Try Again", action: model.reload).buttonStyle(.borderedProminent) }
        } else if let page = model.page {
            WebPageView(page: page.webView).id(ObjectIdentifier(page))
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

/// Settings → Panels → Browser.
private struct BrowserSettingsView: View {
    @Bindable var model: BrowserModel
    @State private var asksToDelete = false

    var body: some View {
        Section {
            Picker("Search with", selection: $model.search) { ForEach(WebSearch.allCases) { Text($0.title).tag($0) } }
        } footer: {
            SettingsNote("For what you type in the address field if it isn’t an address. It is only sent when you press Return.")
        }
        Section {
            Button("Delete Cookies and Data…", role: .destructive) { asksToDelete = true }.disabled(model.isDeleting || model.isDemo)
        } footer: {
            SettingsNote("Pages keep their cookies and sign-ins in macOS’s web storage for Underlay, apart from Safari, Gmail and Slack. Underlay keeps no list of the pages you visit.")
        }
        .alert("Delete what pages stored?", isPresented: $asksToDelete) {
            Button("Delete", role: .destructive) { model.deleteData() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("The open page is closed, and you are signed out of the sites you used in the Browser panel.")
        }
    }
}
