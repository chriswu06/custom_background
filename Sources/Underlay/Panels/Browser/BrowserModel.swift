import AppKit
import UnderlayCore
import WebKit

/// One tab of the browser panel: its page, made at its first address, and what the controls show for it.
@MainActor @Observable
final class BrowserTab: Identifiable {
    let id = UUID()
    fileprivate(set) var page: BrowserPage?
    fileprivate(set) var url: URL?
    fileprivate(set) var title = ""
    fileprivate(set) var isLoading = false
    fileprivate(set) var progress = 0.0
    fileprivate(set) var canGoBack = false
    fileprivate(set) var canGoForward = false
    /// Why there is no page.
    fileprivate(set) var failure: String?
    /// The page that is shown or on its way.
    @ObservationIgnored fileprivate var current: URL?
    /// The address that was asked for last, for another try.
    @ObservationIgnored fileprivate var asked: URL?

    /// A saved tab has one before its page is made.
    var hasAddress: Bool { current != nil }

    /// What the tab strip calls it.
    var name: String { !title.isEmpty ? title : current?.host() ?? "New Tab" }
}

/// The tabs of the browser panel. The panel and its settings share it. While Keep Tabs is on, the open tabs' addresses and
/// titles are saved for the next start, and nothing else: no history, and not the closed tabs. A saved tab loads once it is chosen.
@MainActor @Observable
final class BrowserModel {
    static let shared = BrowserModel(isDemo: false), demo = BrowserModel(isDemo: true)
    /// Cookies and the like, apart from those of the other web panels.
    private static let store = UUID(uuidString: "7C1E5B90-2D4A-4F63-8E17-A95B3C60D2F8")!

    /// The News tab's stories use it too.
    static var dataStore: WKWebsiteDataStore { WKWebsiteDataStore(forIdentifier: store) }

    let isDemo: Bool
    /// In their order on the strip.
    private(set) var tabs: [BrowserTab] = []
    private(set) var selected: BrowserTab?
    private(set) var canReopen = false
    private(set) var isDeleting = false
    var notice: String?
    /// What is in the address field.
    var typed = ""
    /// While the user types, a page that changes its address leaves the field alone.
    var isTyping = false { didSet { if !isTyping, let current = selected?.current { typed = current.absoluteString } } }
    /// Goes up when the address field should have the keyboard.
    var focusCount = 0
    var search: WebSearch { didSet { defaults.set(search.rawValue, forKey: "browser.search") } }
    /// Asked for 2026-12-15 ("Keep my tabs"), so on unless turned off.
    var keepsTabs: Bool {
        didSet {
            defaults.set(keepsTabs, forKey: "browser.keepsTabs")
            if keepsTabs { save() } else { defaults.removeObject(forKey: Self.savedKey) }
        }
    }

    var page: BrowserPage? { selected?.page }
    var url: URL? { selected?.url }
    var title: String { selected?.title ?? "" }
    var isLoading: Bool { selected?.isLoading ?? false }
    var progress: Double { selected?.progress ?? 0 }
    var canGoBack: Bool { selected?.canGoBack ?? false }
    var canGoForward: Bool { selected?.canGoForward ?? false }
    var failure: String? { selected?.failure }

    @ObservationIgnored var context: PanelContext?
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private var order = TabOrder<UUID>()
    @ObservationIgnored private var all: [UUID: BrowserTab] = [:]
    @ObservationIgnored private var closed = ClosedTabs()
    private static let savedKey = "browser.openTabs"

    private init(isDemo: Bool) {
        self.isDemo = isDemo
        defaults = isDemo ? UserDefaults() : .standard
        search = defaults.string(forKey: "browser.search").flatMap(WebSearch.init) ?? .standard
        keepsTabs = defaults.object(forKey: "browser.keepsTabs") as? Bool ?? true
        if !isDemo, keepsTabs { restore() }
    }

    private func restore() {
        let saved = SavedTabs(defaults.data(forKey: Self.savedKey))
        for item in saved.tabs {
            let tab = BrowserTab()
            tab.current = item.address
            tab.title = item.title
            all[tab.id] = tab
            order.add(tab.id)
        }
        if let index = saved.selected, order.ids.indices.contains(index) { order.select(order.ids[index]) }
        // Nothing loads before the panel is shown.
        sync(loads: false)
    }

    /// The open tabs, for the next start.
    private func save() {
        guard !isDemo, keepsTabs else { return }
        let items = tabs.compactMap { tab in (tab.current ?? tab.url).map { SavedTabs.Tab(address: $0, title: tab.title) } }
        defaults.set(SavedTabs(tabs: items, selected: selected.flatMap { chosen in tabs.firstIndex { $0 === chosen } }).data, forKey: Self.savedKey)
    }

    /// A saved tab, or one whose page was closed with the panel, loads when it is chosen and shown.
    func loadSelectedIfNeeded() {
        guard let tab = selected, tab.page == nil, tab.failure == nil, let address = tab.current else { return }
        load(URLRequest(url: address), in: tab)
    }

    // MARK: Addresses

    /// Opens what is in the address field, in the chosen tab.
    func go() {
        guard !isDeleting, let url = WebAddress.url(typed: typed, search: search) else { return }
        open(url)
    }

    /// In the chosen tab, or a new one if there is none.
    func open(_ url: URL) { load(URLRequest(url: url), in: selected ?? addTab()) }

    /// From another panel: in a tab of its own, unless the chosen one is still empty.
    func openInNewTab(_ url: URL) {
        load(URLRequest(url: url), in: selected.flatMap { $0.page == nil ? $0 : nil } ?? addTab())
    }

    private func load(_ request: URLRequest, in tab: BrowserTab) {
        guard let url = request.url else { return }
        let page = tab.page ?? makePage(for: tab)
        tab.asked = url
        tab.current = url
        tab.failure = nil
        if tab === selected {
            typed = url.absoluteString
            notice = nil
        }
        if isDemo {
            page.webView.loadHTMLString(Self.demoPage, baseURL: url)
        } else {
            page.webView.load(request)
        }
        if tab === selected { page.webView.window?.makeFirstResponder(page.webView) }
    }

    func goBack() { page?.webView.goBack() }
    func goForward() { page?.webView.goForward() }

    func reload() {
        guard let tab = selected else { return }
        if tab.failure != nil, let asked = tab.asked { load(URLRequest(url: asked), in: tab) } else { tab.page?.webView.reload() }
    }

    func stop() { page?.webView.stopLoading() }

    /// Front would cover the browser.
    func openOutside(_ url: URL) {
        guard !isDemo else { return }
        context?.showTranslucent()
        NSWorkspace.shared.open(url)
    }

    // MARK: Tabs

    /// ⌘T: an empty tab, with the keyboard in the address field.
    func newTab() {
        guard !isDeleting else { return }
        addTab()
        focusCount += 1
    }

    @discardableResult private func addTab(inBackground: Bool = false) -> BrowserTab {
        let tab = BrowserTab()
        all[tab.id] = tab
        let chosen = order.selected
        order.add(tab.id)
        if inBackground, let chosen { order.select(chosen) }
        sync()
        return tab
    }

    func select(_ tab: BrowserTab) {
        order.select(tab.id)
        sync()
    }

    /// ⌘1 to ⌘9.
    func select(number: Int) { if let id = order.id(forNumber: number), let tab = all[id] { select(tab) } }

    /// ⌃Tab and ⌃⇧Tab.
    func selectNeighbor(after: Bool) { if let id = order.neighbor(after: after), let tab = all[id] { select(tab) } }

    /// ⌘W, or the tab's close button.
    func close(_ tab: BrowserTab) {
        if let url = tab.current ?? tab.url, url.scheme == "https" || url.scheme == "http" { closed.push(url) }
        tab.page?.close()
        all[tab.id] = nil
        order.remove(tab.id)
        sync()
        if selected == nil { focusCount += 1 }
    }

    func closeSelected() { if let selected { close(selected) } }

    /// ⌘⇧T: the last closed tab, at its address; its history stays gone.
    func reopenClosed() {
        guard !isDeleting, let url = closed.pop() else { return }
        load(URLRequest(url: url), in: addTab())
        canReopen = !closed.addresses.isEmpty
    }

    /// After a change of the order or the choice: the strip, the address field and the keyboard follow.
    private func sync(loads: Bool = true) {
        let before = selected
        tabs = order.ids.compactMap { all[$0] }
        selected = order.selected.flatMap { all[$0] }
        canReopen = !closed.addresses.isEmpty
        save()
        guard selected !== before else { return }
        isTyping = false
        typed = selected?.current?.absoluteString ?? ""
        notice = nil
        if let page = selected?.page { Task { page.webView.window?.makeFirstResponder(page.front) } } else if loads { loadSelectedIfNeeded() }
    }

    /// At quit, or when the panel is turned off: every page closes. Kept tabs stay, to load again when chosen; otherwise they go.
    func shutDown() {
        for tab in all.values {
            tab.page?.close()
            tab.page = nil
            tab.isLoading = false
            tab.progress = 0
        }
        if !keepsTabs || isDemo { removeAllTabs() }
        notice = nil
    }

    private func removeAllTabs() {
        all = [:]
        order = TabOrder()
        closed.removeAll()
        sync()
        typed = ""
    }

    /// Cookies, sign-ins and everything else pages stored.
    func deleteData() {
        guard !isDemo, !isDeleting else { return }
        isDeleting = true
        shutDown()
        removeAllTabs()
        defaults.removeObject(forKey: Self.savedKey)
        Task {
            await WKWebsiteDataStore(forIdentifier: Self.store).removeData(ofTypes: WKWebsiteDataStore.allWebsiteDataTypes(), modifiedSince: .distantPast)
            isDeleting = false
        }
    }

    private func makePage(for tab: BrowserTab) -> BrowserPage {
        let page = BrowserPage(dataStore: isDemo ? .nonPersistent() : WKWebsiteDataStore(forIdentifier: Self.store))
        page.onLeave = { [weak self] in self?.openOutside($0) }
        page.onNotice = { [weak self] in self?.notice = $0 }
        page.onNewTab = { [weak self] request, inBackground in
            guard let self else { return }
            load(request, in: addTab(inBackground: inBackground))
        }
        page.onFailure = { [weak self, weak tab] reason in
            guard let self, let tab else { return }
            tab.failure = reason
            // The field keeps the address that didn't work.
            guard reason != nil, let asked = tab.asked else { return }
            tab.current = asked
            if tab === selected, !isTyping { typed = asked.absoluteString }
        }
        page.onChange = { [weak self, weak tab] in if let self, let tab { update(tab) } }
        tab.page = page
        return page
    }

    private func update(_ tab: BrowserTab) {
        let view = tab.page?.webView
        if tab.url != view?.url {
            tab.url = view?.url
            if let url = tab.url, url.scheme != "about" {
                tab.current = url
                if tab === selected, !isTyping { typed = url.absoluteString }
                save()
            }
        }
        let title = view?.title ?? ""
        if title != tab.title {
            tab.title = title
            save()
        }
        tab.isLoading = view?.isLoading ?? false
        tab.progress = view?.estimatedProgress ?? 0
        tab.canGoBack = view?.canGoBack ?? false
        tab.canGoForward = view?.canGoForward ?? false
    }

    private static let demoPage = """
        <!DOCTYPE html><meta charset="utf-8"><title>Harbor Walks</title><style>:root { color-scheme: light dark }
        body { font: 16px/1.6 system-ui; max-width: 640px; margin: 60px auto; padding: 0 24px } h1 { font-size: 34px; line-height: 1.2 } a { color: LinkText }</style>
        <h1>Harbor Walks</h1><p>Four short walks along the water, each back at the ferry in time for lunch. The demo shows this page for every address and loads nothing.</p>
        <p><a href="#east">East pier</a> · <a href="#light">The old lighthouse</a> · <a href="#dunes">Dunes</a></p>
        """
}
