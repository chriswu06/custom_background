import AppKit
import UnderlayCore
import WebKit

/// The web view of the browser panel. Links that ask for a new window open in place. Only small windows that a page opens
/// for something, such as signing in, are windows here too, because the page waits for their answer.
@MainActor
final class BrowserPage: WebHost {
    var onLeave: (URL) -> Void = { _ in }
    var onChange: () -> Void = {}
    /// Nil once a page arrives.
    var onFailure: (String?) -> Void = { _ in }

    private var windows: [NSWindow] = []
    private var observations: [NSKeyValueObservation] = []
    private var lastCrash: Date?

    init(dataStore: WKWebsiteDataStore) {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = dataStore
        configuration.preferences.javaScriptCanOpenWindowsAutomatically = false
        configuration.applicationNameForUserAgent = Self.browserName
        super.init(name: "Browser", webView: WKWebView(frame: CGRect(x: 0, y: 0, width: 1200, height: 800), configuration: configuration))
        webView.navigationDelegate = self
        webView.uiDelegate = self
        webView.allowsBackForwardNavigationGestures = true
        webView.allowsMagnification = true
        webView.setAccessibilityLabel("Web page")
        func watch<Value>(_ path: KeyPath<WKWebView, Value>) -> NSKeyValueObservation {
            webView.observe(path) { [weak self] _, _ in MainActor.assumeIsolated { self?.onChange() } }
        }
        observations = [watch(\.url), watch(\.title), watch(\.isLoading), watch(\.estimatedProgress), watch(\.canGoBack), watch(\.canGoForward)]
    }

    func close() {
        observations = []
        webView.navigationDelegate = nil
        webView.uiDelegate = nil
        webView.stopLoading()
        webView.removeFromSuperview()
        windows.forEach { $0.close() }
    }

    // MARK: Windows

    override func makeWindow(_ configuration: WKWebViewConfiguration, for action: WKNavigationAction, from opener: WKWebView,
                             features: WKWindowFeatures) -> WKWebView? {
        guard let width = features.width?.doubleValue, let height = features.height?.doubleValue else {
            if action.request.url?.absoluteString.isEmpty == false { opener.load(action.request) }
            return nil
        }
        let page = WKWebView(frame: CGRect(x: 0, y: 0, width: min(max(width, 320), 1200), height: min(max(height, 240), 900)), configuration: configuration)
        page.navigationDelegate = self
        page.uiDelegate = self
        let window = NSWindow(contentRect: page.frame, styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        window.level = AuxWindows.level
        window.title = action.request.url?.host() ?? "New Window"
        window.contentView = page
        window.delegate = self
        window.center()
        windows.append(window)
        window.makeKeyAndOrderFront(nil)
        return page
    }

    override func closeWindow(_ window: WKWebView) { if window !== webView { window.window?.close() } }
}

extension BrowserPage: NSWindowDelegate {
    func windowWillClose(_ notification: Notification) {
        guard let window = notification.object as? NSWindow else { return }
        (window.contentView as? WKWebView)?.stopLoading()
        windows.removeAll { $0 === window }
    }
}

extension BrowserPage: WKNavigationDelegate {
    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
                 decisionHandler: @escaping @MainActor (WKNavigationActionPolicy) -> Void) {
        // `makeWindow` decides about new windows.
        guard let url = action.request.url, let frame = action.targetFrame else { return decisionHandler(action.request.url == nil ? .cancel : .allow) }
        if action.shouldPerformDownload, url.scheme == "https" || url.scheme == "blob" { return decisionHandler(.download) }
        switch WebAddress.decide(url, isMainFrame: frame.isMainFrame, isLink: action.navigationType == .linkActivated) {
        case .load: decisionHandler(.allow)
        case .instead(let secure):
            decisionHandler(.cancel)
            // What a form sends is never sent again somewhere else.
            if action.request.httpMethod == "GET" { webView.load(URLRequest(url: secure)) } else { onNotice("This form isn’t sent, because its connection isn’t secure.") }
        case .openOutside(let url):
            decisionHandler(.cancel)
            onLeave(url)
        case .refuse(let kind):
            decisionHandler(.cancel)
            if let kind { onNotice("Underlay does not open “\(kind):” links.") }
        }
    }

    func webView(_ webView: WKWebView, decidePolicyFor response: WKNavigationResponse,
                 decisionHandler: @escaping @MainActor (WKNavigationResponsePolicy) -> Void) {
        let http = response.response as? HTTPURLResponse
        let isAttachment = http?.value(forHTTPHeaderField: "Content-Disposition")?.lowercased().hasPrefix("attachment") ?? false
        decisionHandler(isAttachment || !response.canShowMIMEType ? .download : .allow)
    }

    func webView(_ webView: WKWebView, navigationAction: WKNavigationAction, didBecome download: WKDownload) { download.delegate = self }
    func webView(_ webView: WKWebView, navigationResponse: WKNavigationResponse, didBecome download: WKDownload) { download.delegate = self }

    func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!) {
        // Whose page it is, as there is no address field.
        if webView === self.webView { onFailure(nil) } else if let host = webView.url?.host() { webView.window?.title = host }
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: any Error) {
        let error = error as NSError
        // Stopped by another load, or by one of the decisions above.
        let isStopped = error.code == NSURLErrorCancelled || (error.domain == "WebKitErrorDomain" && error.code == 102)
        guard !isStopped else { return }
        if webView === self.webView { onFailure(error.localizedDescription) } else { onNotice(error.localizedDescription) }
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        guard webView === self.webView else { return closeWindow(webView) }
        defer { lastCrash = Date() }
        if let lastCrash, lastCrash.timeIntervalSinceNow > -30 { return onFailure("The page stopped working.") }
        webView.reload()
    }
}
