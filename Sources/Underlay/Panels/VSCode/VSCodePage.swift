import AppKit
import UnderlayCore
import WebKit

/// The web view with the editor. It stays on the server's own pages; everything else goes to the
/// browser or is refused.
@MainActor
final class VSCodePage: WebHost {
    var onLeave: (URL) -> Void = { _ in }
    var onFailure: (String) -> Void = { _ in }
    var onOpen: (VSCodeAddress.Opened) -> Void = { _ in }

    private let address: VSCodeAddress
    private let rules: VSCodeWebRules
    /// Blank windows the page opened, before it says where they should go.
    private var blankWindows: [WKWebView] = []
    private var lastCrash: Date?
    private var hasPage = false

    /// VS Code reserves ⌘1 to ⌘9 and ⌥⌘← → for the browser unless the page is an app's window, which
    /// this one is.
    private static let isAppWindow = WKUserScript(source: """
        const real = window.matchMedia.bind(window);
        window.matchMedia = query => real(query.includes('display-mode: standalone') ? 'all' : query);
        """, injectionTime: .atDocumentStart, forMainFrameOnly: true)

    init(address: VSCodeAddress, dataStore: WKWebsiteDataStore) {
        self.address = address
        rules = VSCodeWebRules(port: address.port)
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = dataStore
        configuration.preferences.javaScriptCanOpenWindowsAutomatically = false
        // VS Code supports Safari, and handles its peculiarities only if it sees this name.
        configuration.applicationNameForUserAgent = "Version/18.0 Safari/605.1.15"
        configuration.userContentController.addUserScript(Self.isAppWindow)
        super.init(name: "VS Code", webView: WKWebView(frame: .zero, configuration: configuration))
        webView.navigationDelegate = self
        webView.uiDelegate = self
        webView.setAccessibilityLabel("VS Code editor")
    }

    func open(_ path: String?) { webView.load(URLRequest(url: address.url(opening: path))) }

    func reload() { webView.reload() }

    func close() {
        silence(webView)
        webView.navigationDelegate = nil
        webView.uiDelegate = nil
        webView.stopLoading()
        webView.removeFromSuperview()
        blankWindows = []
    }

    /// Follows a link that asks for a window of its own.
    private func follow(_ url: URL) {
        switch rules.decide(url, isMainFrame: true, isClick: true) {
        // There is one editor here, so “New Window” takes its place. It keeps what was not saved.
        case .load: webView.load(URLRequest(url: url))
        case .openOutside(let url): onLeave(url)
        case .refuse(let kind): refuse(kind)
        }
    }

    private func refuse(_ kind: String?) {
        guard let kind else { return }
        onNotice("Underlay does not open “\(kind):” links.")
    }

    // MARK: Its windows

    override func makeWindow(_ configuration: WKWebViewConfiguration, for action: WKNavigationAction, from opener: WKWebView,
                             features: WKWindowFeatures) -> WKWebView? {
        if let url = action.request.url, !url.absoluteString.isEmpty, url.absoluteString != "about:blank" {
            follow(url)
            return nil
        }
        // To open a link, VS Code opens a blank window first and then sends that to the address.
        let blank = WKWebView(frame: .zero, configuration: configuration)
        blank.navigationDelegate = self
        blank.uiDelegate = self
        blankWindows.append(blank)
        return blank
    }

    override func closeWindow(_ window: WKWebView) { blankWindows.removeAll { $0 === window } }
}

// MARK: - Where it goes

extension VSCodePage: WKNavigationDelegate {
    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
                 decisionHandler: @escaping @MainActor (WKNavigationActionPolicy) -> Void) {
        guard let url = action.request.url else { return decisionHandler(.cancel) }
        if webView !== self.webView {
            if url.absoluteString.isEmpty || url.absoluteString == "about:blank" { return decisionHandler(.allow) }
            decisionHandler(.cancel)
            blankWindows.removeAll { $0 === webView }
            return follow(url)
        }
        // `createWebViewWith` decides about new windows.
        guard let frame = action.targetFrame else { return decisionHandler(.allow) }
        // A file the page made itself, or one of the server's.
        if action.shouldPerformDownload, rules.decide(url, isMainFrame: false, isClick: false) == .load {
            return decisionHandler(.download)
        }
        switch rules.decide(url, isMainFrame: frame.isMainFrame, isClick: action.navigationType == .linkActivated) {
        case .load:
            decisionHandler(.allow)
        case .openOutside(let url):
            decisionHandler(.cancel)
            onLeave(url)
        case .refuse(let kind):
            decisionHandler(.cancel)
            refuse(kind)
        }
    }

    func webView(_ webView: WKWebView, decidePolicyFor response: WKNavigationResponse,
                 decisionHandler: @escaping @MainActor (WKNavigationResponsePolicy) -> Void) {
        let http = response.response as? HTTPURLResponse
        if response.isForMainFrame, let status = http?.statusCode, status >= 400 {
            decisionHandler(.cancel)
            let message = "VS Code’s server answered with error \(status)."
            // A bad link must not take the editor away.
            return hasPage ? onNotice(message) : onFailure(message)
        }
        let isAttachment = http?.value(forHTTPHeaderField: "Content-Disposition")?.lowercased().hasPrefix("attachment") ?? false
        decisionHandler(isAttachment || !response.canShowMIMEType ? .download : .allow)
    }

    func webView(_ webView: WKWebView, navigationAction: WKNavigationAction, didBecome download: WKDownload) {
        download.delegate = self
    }

    func webView(_ webView: WKWebView, navigationResponse: WKNavigationResponse, didBecome download: WKDownload) {
        download.delegate = self
    }

    func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!) {
        guard webView === self.webView else { return }
        hasPage = true
        guard let opened = webView.url.flatMap(VSCodeAddress.opened) else { return }
        onOpen(opened)
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: any Error) {
        let error = error as NSError
        // Stopped by another load, or by one of the decisions above.
        let isStopped = error.code == NSURLErrorCancelled || (error.domain == "WebKitErrorDomain" && error.code == 102)
        guard webView === self.webView, !isStopped else { return }
        onFailure("The editor could not be loaded: \(error.localizedDescription)")
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        guard webView === self.webView else { return }
        defer { lastCrash = Date() }
        // The server, its terminals and unsaved files are still there. But it must not go on forever.
        if let lastCrash, lastCrash.timeIntervalSinceNow > -30 { return onFailure("The editor’s page stopped working.") }
        webView.reload()
    }
}
