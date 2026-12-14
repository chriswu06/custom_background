import AppKit
import UnderlayCore
import WebKit

/// The one page of the browser panel. The panel and its settings share it.
@MainActor @Observable
final class BrowserModel {
    static let shared = BrowserModel(isDemo: false), demo = BrowserModel(isDemo: true)
    /// Cookies and the like, apart from those of the other web panels.
    private static let store = UUID(uuidString: "7C1E5B90-2D4A-4F63-8E17-A95B3C60D2F8")!

    /// The News tab's stories use it too.
    static var dataStore: WKWebsiteDataStore { WKWebsiteDataStore(forIdentifier: store) }

    let isDemo: Bool
    private(set) var page: BrowserPage?
    private(set) var url: URL?
    private(set) var title = ""
    private(set) var isLoading = false
    private(set) var progress = 0.0
    private(set) var canGoBack = false
    private(set) var canGoForward = false
    /// Why there is no page.
    private(set) var failure: String?
    private(set) var isDeleting = false
    var notice: String?
    /// What is in the address field.
    var typed = ""
    /// While the user types, a page that changes its address leaves the field alone.
    var isTyping = false { didSet { if !isTyping, let current { typed = current.absoluteString } } }
    /// Goes up when the address field should have the keyboard.
    var focusCount = 0
    var search: WebSearch { didSet { defaults.set(search.rawValue, forKey: "browser.search") } }

    @ObservationIgnored var context: PanelContext?
    @ObservationIgnored private let defaults: UserDefaults
    /// The page that is shown or on its way.
    @ObservationIgnored private var current: URL?
    /// The address that was asked for last, for another try.
    @ObservationIgnored private var asked: URL?

    private init(isDemo: Bool) {
        self.isDemo = isDemo
        defaults = isDemo ? UserDefaults() : .standard
        search = defaults.string(forKey: "browser.search").flatMap(WebSearch.init) ?? .google
    }

    /// Opens what is in the address field.
    func go() {
        guard !isDeleting, let url = WebAddress.url(typed: typed, search: search) else { return }
        open(url)
    }

    func open(_ url: URL) {
        let page = page ?? makePage()
        asked = url
        current = url
        typed = url.absoluteString
        notice = nil
        failure = nil
        if isDemo {
            page.webView.loadHTMLString(Self.demoPage, baseURL: url)
        } else {
            page.webView.load(URLRequest(url: url))
        }
        page.webView.window?.makeFirstResponder(page.webView)
    }

    func goBack() { page?.webView.goBack() }
    func goForward() { page?.webView.goForward() }

    func reload() {
        if failure != nil, let asked { open(asked) } else { page?.webView.reload() }
    }

    func stop() { page?.webView.stopLoading() }

    /// Front would cover the browser.
    func openOutside(_ url: URL) {
        guard !isDemo else { return }
        context?.showTranslucent()
        NSWorkspace.shared.open(url)
    }

    func shutDown() {
        page?.close()
        page = nil
        failure = nil
        notice = nil
        typed = ""
        current = nil
        update()
    }

    /// Cookies, sign-ins and everything else pages stored.
    func deleteData() {
        guard !isDemo, !isDeleting else { return }
        isDeleting = true
        shutDown()
        Task {
            await WKWebsiteDataStore(forIdentifier: Self.store).removeData(ofTypes: WKWebsiteDataStore.allWebsiteDataTypes(), modifiedSince: .distantPast)
            isDeleting = false
        }
    }

    private func makePage() -> BrowserPage {
        let page = BrowserPage(dataStore: isDemo ? .nonPersistent() : WKWebsiteDataStore(forIdentifier: Self.store))
        page.onLeave = { [weak self] in self?.openOutside($0) }
        page.onNotice = { [weak self] in self?.notice = $0 }
        page.onFailure = { [weak self] reason in
            guard let self else { return }
            failure = reason
            // The field keeps the address that didn't work.
            guard reason != nil, let asked else { return }
            current = asked
            if !isTyping { typed = asked.absoluteString }
        }
        page.onChange = { [weak self] in self?.update() }
        self.page = page
        return page
    }

    private func update() {
        let view = page?.webView
        if url != view?.url {
            url = view?.url
            if let url, url.scheme != "about" {
                current = url
                if !isTyping { typed = url.absoluteString }
            }
        }
        title = view?.title ?? ""
        isLoading = view?.isLoading ?? false
        progress = view?.estimatedProgress ?? 0
        canGoBack = view?.canGoBack ?? false
        canGoForward = view?.canGoForward ?? false
    }

    private static let demoPage = """
        <!DOCTYPE html><meta charset="utf-8"><title>Harbor Walks</title><style>:root { color-scheme: light dark }
        body { font: 16px/1.6 system-ui; max-width: 640px; margin: 60px auto; padding: 0 24px } h1 { font-size: 34px; line-height: 1.2 } a { color: LinkText }</style>
        <h1>Harbor Walks</h1><p>Four short walks along the water, each back at the ferry in time for lunch. The demo shows this page for every address and loads nothing.</p>
        <p><a href="#east">East pier</a> · <a href="#light">The old lighthouse</a> · <a href="#dunes">Dunes</a></p>
        """
}
