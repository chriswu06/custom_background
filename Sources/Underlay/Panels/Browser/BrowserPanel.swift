import AppKit
import SwiftUI
import UnderlayCore

/// A small browser: tabs, with an address field.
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
        if let page = model.page?.front, page.window != nil { view.window?.makeFirstResponder(page) } else { model.focusCount += 1 }
    }

    func didShow() { model.loadSelectedIfNeeded() }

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
            if model.places.count > 1 || model.shownPair != nil { TabStrip(model: model, isShown: isShown).opacity(overlay.isInteractive ? 1 : 0) }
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
            button("plus", "New Tab", key: "t", isOn: true, action: model.newTab)
            button("rectangle.split.2x1", "Open New Tab Beside", isOn: model.canSplit, action: model.newTabBeside)
            shortcuts
        }
        .buttonStyle(.borderless)
        .padding(.horizontal, PanelMetrics.sidePadding)
        .padding(.vertical, 6)
        .opacity(overlay.isInteractive ? 1 : 0)
    }

    /// As in other browsers: ⌘L, ⌘W, ⌘⇧T, ⌘1 to ⌘9, ⌃Tab and ⌃⇧Tab.
    @ViewBuilder private var shortcuts: some View {
        Group {
            Button("") { isInAddress = true }.keyboardShortcut("l")
            Button("") { model.closeSelected() }.keyboardShortcut("w").disabled(model.selected == nil)
            Button("") { model.reopenClosed() }.keyboardShortcut("t", modifiers: [.command, .shift]).disabled(!model.canReopen)
            ForEach(1...9, id: \.self) { number in
                Button("") { model.select(number: number) }.keyboardShortcut(KeyEquivalent(Character("\(number)"))).disabled(model.places.count < 2)
            }
            Button("") { model.selectNeighbor(after: true) }.keyboardShortcut(.tab, modifiers: .control).disabled(model.places.count < 2)
            Button("") { model.selectNeighbor(after: false) }.keyboardShortcut(.tab, modifiers: [.control, .shift]).disabled(model.places.count < 2)
        }
        .disabled(!isShown)
        .frame(width: 0, height: 0).opacity(0).accessibilityHidden(true)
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
        if let pair = model.shownPair {
            SplitPages(model: model, first: pair.first, second: pair.second, isInteractive: overlay.isInteractive)
        } else {
            BrowserPageContent(model: model, tab: model.selected)
        }
    }
}

/// The tabs, once there are two: the chosen one raised, each with its close button.
private struct TabStrip: View {
    let model: BrowserModel
    let isShown: Bool

    var body: some View {
        ScrollViewReader { scroller in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 4) {
                    ForEach(Array(model.places.enumerated()), id: \.element.id) { index, place in
                        switch place {
                        case .single(let tab):
                            chip(tab, number: index + 1).id(place.id)
                        case .pair(let first, let second):
                            HStack(spacing: 0) {
                                chip(first, number: index + 1)
                                Rectangle().fill(.primary.opacity(0.2)).frame(width: 1, height: 16).accessibilityHidden(true)
                                chip(second, number: index + 1)
                            }
                            .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(.primary.opacity(0.14)))
                            .accessibilityElement(children: .contain)
                            .accessibilityLabel("Side by side: \(first.name) and \(second.name)")
                            .id(place.id)
                        }
                    }
                }
                .padding(.horizontal, PanelMetrics.sidePadding)
            }
            .onChange(of: model.selected?.id) { _, id in
                // A pair is found by its left side.
                let place = model.shownPair?.first.id ?? id
                if let place { withAnimation(.smooth(duration: 0.2)) { scroller.scrollTo(place) } }
            }
        }
        .frame(height: 30)
        .padding(.bottom, 6)
        .disabled(!isShown)
    }

    private func chip(_ tab: BrowserTab, number: Int) -> some View {
        TabChip(tab: tab, number: number, isChosen: tab === model.selected,
                choose: { model.select(tab) }, close: { model.close(tab) },
                showBeside: model.canShowBesideCurrent(tab) ? { model.showBesideCurrent(tab) } : nil,
                openBeside: model.isPaired(tab) ? nil : { model.openNewTab(beside: tab) },
                separate: model.isPaired(tab) ? { model.separate(tab) } : nil)
    }
}

private struct TabChip: View {
    let tab: BrowserTab
    let number: Int
    let isChosen: Bool
    let choose: () -> Void
    let close: () -> Void
    /// The menu's side by side items, where they apply.
    var showBeside: (() -> Void)?
    var openBeside: (() -> Void)?
    var separate: (() -> Void)?
    @State private var isHovered = false

    var body: some View {
        HStack(spacing: 4) {
            Button(action: close) { Image(systemName: "xmark").font(.system(size: 9, weight: .bold)).frame(width: 16, height: 16).contentShape(.rect) }
                .buttonStyle(.borderless)
                .opacity(isChosen || isHovered ? 1 : 0)
                .help("Close Tab (⌘W)")
                .accessibilityLabel("Close \(tab.name)")
            if tab.isLoading { ProgressView().controlSize(.mini).accessibilityHidden(true) }
            Text(tab.name)
                .font(.callout.weight(isChosen ? .semibold : .regular))
                .foregroundStyle(isChosen ? .primary : .secondary)
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.leading, 5).padding(.trailing, 10)
        .frame(minWidth: 110, idealWidth: 190, maxWidth: 220, minHeight: 28, maxHeight: 28)
        .fixedSize(horizontal: true, vertical: false)
        .background(isChosen ? AnyShapeStyle(.primary.opacity(0.11)) : AnyShapeStyle(.primary.opacity(isHovered ? 0.06 : 0)), in: .rect(cornerRadius: 8))
        .contentShape(.rect)
        .onTapGesture(perform: choose)
        .onHover { isHovered = $0 }
        .help(number <= 8 ? "\(tab.name) (⌘\(number))" : tab.name)
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(isChosen ? [.isButton, .isSelected] : .isButton)
        .accessibilityAction(named: "Choose", choose)
        .contextMenu {
            if let showBeside { Button("Show Beside Current Tab", action: showBeside) }
            if let openBeside { Button("Open New Tab Beside", action: openBeside) }
            if let separate { Button("Separate Tabs", action: separate) }
            if showBeside != nil || openBeside != nil || separate != nil { Divider() }
            Button("Close Tab", action: close)
            if let url = tab.url { Button("Copy Address") { NSPasteboard.general.clearContents(); NSPasteboard.general.setString(url.absoluteString, forType: .string) } }
        }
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
            Toggle("Keep tabs when Underlay quits", isOn: $model.keepsTabs).disabled(model.isDemo)
        } footer: {
            SettingsNote("Underlay saves the address and title of each open tab, in its own settings on this Mac, and opens them again at the next start. It keeps no history and no list of closed tabs. Turning this off forgets the saved tabs.")
        }
        Section {
            Button("Delete Cookies and Data…", role: .destructive) { asksToDelete = true }.disabled(model.isDeleting || model.isDemo)
        } footer: {
            SettingsNote("Pages keep their cookies and sign-ins in macOS’s web storage for Underlay, apart from Safari, Gmail and Slack. Underlay keeps no history of the pages you visit; only the open tabs, while Keep Tabs is on.")
        }
        .alert("Delete what pages stored?", isPresented: $asksToDelete) {
            Button("Delete", role: .destructive) { model.deleteData() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("The open tabs are closed and forgotten, and you are signed out of the sites you used in the Browser panel.")
        }
    }
}
