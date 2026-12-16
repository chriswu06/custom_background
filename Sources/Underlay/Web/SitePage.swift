import AppKit
import UnderlayCore
import WebKit

/// The web view with a site's app, and the windows the app opens, which lie over it inside the tab. Links that leave the app go to the browser.
@MainActor
final class SitePage: WebHost {
    var onLeave: (URL) -> Void = { _ in }
    /// The main page shows another address, or the same one with another title.
    var onChange: () -> Void = {}
    var onFailure: (String) -> Void = { _ in }

    /// Where a page is, and where it is being sent. A way in over several pages counts as one.
    private struct Place {
        var shown: URL?
        var next: URL?
        /// For a window: the first address it was sent to.
        var start: URL?
    }

    private let site: WebSite
    private var places: [ObjectIdentifier: Place] = [:]
    private var windows: [WKWebView] = []
    private var observations: [NSKeyValueObservation] = []
    private var lastCrash: Date?

    /// The address of the main page, or nil before there is one.
    var address: URL? { places[ObjectIdentifier(webView)]?.shown == nil ? nil : webView.url }

    init(site: WebSite, dataStore: WKWebsiteDataStore) {
        self.site = site
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = dataStore
        configuration.preferences.javaScriptCanOpenWindowsAutomatically = false
        // It counts what is unread while another panel is on screen.
        configuration.preferences.inactiveSchedulingPolicy = .none
        configuration.applicationNameForUserAgent = Self.browserName
        PageLocation.add(to: configuration, for: site)
        PageTyping.add(to: configuration)
        // Pages lay themselves out even before the panel is shown.
        super.init(name: site.name, webView: WKWebView(frame: CGRect(x: 0, y: 0, width: 1200, height: 800), configuration: configuration))
        webView.navigationDelegate = self
        webView.uiDelegate = self
        webView.allowsBackForwardNavigationGestures = true
        webView.setAccessibilityLabel(site.name)
        observations = [
            webView.observe(\.title) { [weak self] _, _ in MainActor.assumeIsolated { self?.onChange() } },
            webView.observe(\.url) { [weak self] _, _ in MainActor.assumeIsolated { self?.onChange() } },
        ]
    }

    /// The site's first page, or another one of its pages.
    func open(_ url: URL? = nil) {
        windows.forEach(closeWindow)
        webView.load(URLRequest(url: url ?? site.start))
    }

    /// The window on top, or else the page.
    var front: WKWebView { stack.front }

    /// Back in the window on top; one that can't go back closes, which returns to the page.
    func goBack() {
        let page = stack.front
        if page === webView || page.canGoBack { page.goBack() } else { closeWindow(page) }
    }

    /// Also after a first try that failed.
    func reload() { if address == nil { open() } else { webView.reload() } }

    func close() {
        observations = []
        for page in windows + [webView] {
            silence(page)
            page.navigationDelegate = nil
            page.uiDelegate = nil
            page.stopLoading()
        }
        stack.removeAll()
        stack.removeFromSuperview()
        windows = []
        places = [:]
    }

    private func refuse(_ kind: String?) {
        if let kind { onNotice("Underlay does not open “\(kind):” links.") }
    }

    // MARK: Windows

    override func makeWindow(_ configuration: WKWebViewConfiguration, for action: WKNavigationAction, from opener: WKWebView,
                             features: WKWindowFeatures) -> WKWebView? {
        let address = action.request.url.flatMap { $0.absoluteString.isEmpty ? nil : $0 } ?? URL(string: "about:blank")!
        let origin = places[ObjectIdentifier(opener)]?.shown
        switch site.decide(address, from: origin, isMainFrame: true, opensWindow: true) {
        case .openOutside(let url): onLeave(url); return nil
        case .refuse(let kind): refuse(kind); return nil
        case .load:
            // A page of the app itself, such as a document or another account: the tab shows it.
            windows.forEach(closeWindow)
            webView.load(action.request)
            return nil
        case .openWindow: break
        }
        let page = WKWebView(frame: stack.bounds, configuration: configuration)
        page.navigationDelegate = self
        page.uiDelegate = self
        page.allowsBackForwardNavigationGestures = true
        windows.append(page)
        places[ObjectIdentifier(page)] = Place(shown: nil, next: origin, start: address.scheme == "about" ? nil : address)
        stack.add(page)
        return page
    }

    override func closeWindow(_ window: WKWebView) {
        guard window !== webView, windows.contains(where: { $0 === window }) else { return }
        window.navigationDelegate = nil
        window.uiDelegate = nil
        window.stopLoading()
        windows.removeAll { $0 === window }
        places[ObjectIdentifier(window)] = nil
        stack.remove(window)
    }

    /// Says whose page it is while that isn't the site's own.
    private func showWindow(of page: WKWebView, isLater: Bool = false) {
        guard stack.contains(page), let url = page.url else { return }
        // A blank one is usually sent somewhere else at once.
        if url.scheme == "about", !stack.isShown(page), !isLater {
            Task { [weak self, weak page] in
                try? await Task.sleep(for: .milliseconds(600))
                if let page { self?.showWindow(of: page, isLater: true) }
            }
            return
        }
        stack.show(page, title: site.isApp(url) ? (page.title.flatMap { $0.isEmpty ? nil : $0 } ?? name) : url.host() ?? name)
    }
}

// MARK: - Where it goes

extension SitePage: WKNavigationDelegate {
    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
                 decisionHandler: @escaping @MainActor (WKNavigationActionPolicy) -> Void) {
        // `makeWindow` decides about new windows.
        guard let url = action.request.url, let frame = action.targetFrame else { return decisionHandler(action.request.url == nil ? .cancel : .allow) }
        if action.shouldPerformDownload, url.scheme == "https" || url.scheme == "blob" { return decisionHandler(.download) }
        let id = ObjectIdentifier(webView), place = places[id] ?? Place()
        if webView !== self.webView, frame.isMainFrame {
            if place.start == nil, url.scheme != "about" { places[id]?.start = url }
            // Another account was added or chosen in the window: the tab shows it, and the window has done its work.
            if action.request.httpMethod == "GET", site.isBackFromAccounts(url, windowStartedAt: places[id]?.start) {
                decisionHandler(.cancel)
                closeWindow(webView)
                self.webView.load(action.request)
                return
            }
        }
        switch site.decide(url, from: place.next ?? place.shown, isMainFrame: frame.isMainFrame, opensWindow: false) {
        case .load where site.staysInPlace && webView !== self.webView && place.shown == nil && site.isApp(url):
            // A blank window that was only made to open a document.
            decisionHandler(.cancel)
            closeWindow(webView)
            self.webView.load(action.request)
        case .load, .openWindow:
            if frame.isMainFrame, url.scheme != "about", url.scheme != "blob" { places[id, default: Place()].next = url }
            decisionHandler(.allow)
        case .openOutside(let url):
            decisionHandler(.cancel)
            places[id]?.next = nil
            onLeave(url)
            // A blank window that was only made to open a link.
            if webView !== self.webView, place.shown == nil { closeWindow(webView) }
        case .refuse(let kind):
            decisionHandler(.cancel)
            refuse(kind)
        }
    }

    func webView(_ webView: WKWebView, decidePolicyFor response: WKNavigationResponse,
                 decisionHandler: @escaping @MainActor (WKNavigationResponsePolicy) -> Void) {
        let http = response.response as? HTTPURLResponse
        let isAttachment = http?.value(forHTTPHeaderField: "Content-Disposition")?.lowercased().hasPrefix("attachment") ?? false
        decisionHandler(isAttachment || !response.canShowMIMEType ? .download : .allow)
    }

    func webView(_ webView: WKWebView, navigationAction: WKNavigationAction, didBecome download: WKDownload) {
        download.delegate = self
    }

    func webView(_ webView: WKWebView, navigationResponse: WKNavigationResponse, didBecome download: WKDownload) {
        download.delegate = self
        // A window that was only opened for the file stays blank.
        if webView !== self.webView, places[ObjectIdentifier(webView)]?.shown == nil { closeWindow(webView) }
    }

    func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!) {
        // A blank window still belongs to the page that opened it, which decides where it may go next.
        if webView.url?.scheme != "about" {
            let id = ObjectIdentifier(webView)
            places[id, default: Place()].shown = webView.url
            places[id]?.next = nil
        }
        if webView === self.webView { onChange() } else { showWindow(of: webView) }
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        if webView !== self.webView { showWindow(of: webView) }
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: any Error) {
        let error = error as NSError
        // Stopped by another load, or by one of the decisions above.
        let isStopped = error.code == NSURLErrorCancelled || (error.domain == "WebKitErrorDomain" && error.code == 102)
        guard !isStopped else { return }
        places[ObjectIdentifier(webView)]?.next = nil
        if webView === self.webView { onFailure(error.localizedDescription) } else { onNotice(error.localizedDescription) }
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        guard webView === self.webView else { return closeWindow(webView) }
        defer { lastCrash = Date() }
        if let lastCrash, lastCrash.timeIntervalSinceNow > -30 { return onFailure("The page stopped working.") }
        webView.reload()
    }
}
