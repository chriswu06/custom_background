import AppKit
import WebKit

/// What any web page in Underlay may ask for: messages, files to upload, and downloads. The camera and the microphone are
/// refused. Where a page may go is up to the subclass.
@MainActor
class WebHost: NSObject {
    /// The main page. Questions appear over the window of the page that asks.
    let webView: WKWebView
    /// In the title of messages from a page on this Mac.
    let name: String
    var onNotice: (String) -> Void = { _ in }

    /// This is the engine of the Mac's Safari, so it says so, with the version that is installed. Slack turns away versions it thinks are old.
    static let browserName: String = {
        let safari = Bundle(path: "/Applications/Safari.app")?.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
        return "Version/\(safari ?? "18.6") Safari/605.1.15"
    }()

    /// The page with the windows it opened, for the panel to show.
    private(set) lazy var stack: WebStack = {
        let stack = WebStack(main: webView)
        stack.onClose = { [weak self] in self?.closeWindow($0) }
        return stack
    }()

    init(name: String, webView: WKWebView) {
        self.name = name
        self.webView = webView
        super.init()
    }

    /// A window the page opens, or nil if there is none. It has to be made with this configuration.
    func makeWindow(_ configuration: WKWebViewConfiguration, for action: WKNavigationAction, from opener: WKWebView,
                    features: WKWindowFeatures) -> WKWebView? { nil }
    /// The page closed one of them.
    func closeWindow(_ window: WKWebView) {}

    /// A closed page goes silent at once, before it is freed: its sound and video stop, and so does picture in picture.
    func silence(_ page: WKWebView) {
        page.pauseAllMediaPlayback()
        page.setAllMediaPlaybackSuspended(true)
        page.closeAllMediaPresentations()
    }
}

// MARK: - What it asks for

extension WebHost: WKUIDelegate {
    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
                 for action: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        makeWindow(configuration, for: action, from: webView, features: windowFeatures)
    }

    func webViewDidClose(_ webView: WKWebView) { closeWindow(webView) }

    func webView(_ webView: WKWebView, runJavaScriptAlertPanelWithMessage message: String, initiatedByFrame frame: WKFrameInfo,
                 completionHandler: @escaping @MainActor () -> Void) {
        ask(message, from: frame, in: webView, buttons: ["OK"]) { _ in completionHandler() }
    }

    func webView(_ webView: WKWebView, runJavaScriptConfirmPanelWithMessage message: String, initiatedByFrame frame: WKFrameInfo,
                 completionHandler: @escaping @MainActor (Bool) -> Void) {
        ask(message, from: frame, in: webView, buttons: ["OK", "Cancel"]) { completionHandler($0) }
    }

    func webView(_ webView: WKWebView, runJavaScriptTextInputPanelWithPrompt prompt: String, defaultText: String?,
                 initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping @MainActor (String?) -> Void) {
        let field = NSTextField(frame: CGRect(x: 0, y: 0, width: 230, height: 24))
        field.stringValue = defaultText ?? ""
        field.setAccessibilityLabel(prompt)
        ask(prompt, from: frame, in: webView, buttons: ["OK", "Cancel"], field: field) { completionHandler($0 ? field.stringValue : nil) }
    }

    /// Over the panel, as a sheet. Without a window the answer is no. It says which site asks, so that no page can pass its
    /// question off as Underlay's.
    private func ask(_ message: String, from frame: WKFrameInfo, in webView: WKWebView, buttons: [String], field: NSTextField? = nil, answer: @escaping (Bool) -> Void) {
        guard let window = webView.window else { return answer(false) }
        let alert = NSAlert()
        let host = frame.securityOrigin.host
        alert.messageText = host.isEmpty || host == "127.0.0.1" ? name : host
        alert.informativeText = message
        buttons.forEach { alert.addButton(withTitle: $0) }
        alert.accessoryView = field
        alert.window.initialFirstResponder = field
        alert.beginSheetModal(for: window) { answer($0 == .alertFirstButtonReturn) }
    }

    func webView(_ webView: WKWebView, runOpenPanelWith parameters: WKOpenPanelParameters, initiatedByFrame frame: WKFrameInfo,
                 completionHandler: @escaping @MainActor ([URL]?) -> Void) {
        guard let window = webView.window else { return completionHandler(nil) }
        FilePanels.chooseFiles(for: window, several: parameters.allowsMultipleSelection,
                                     folders: parameters.allowsDirectories, completion: completionHandler)
    }

    func webView(_ webView: WKWebView, requestMediaCapturePermissionFor origin: WKSecurityOrigin,
                 initiatedByFrame frame: WKFrameInfo, type: WKMediaCaptureType,
                 decisionHandler: @escaping @MainActor (WKPermissionDecision) -> Void) {
        decisionHandler(.deny)
    }
}

// MARK: - Downloads

extension WebHost: WKDownloadDelegate {
    func download(_ download: WKDownload, decideDestinationUsing response: URLResponse, suggestedFilename: String,
                  completionHandler: @escaping @MainActor (URL?) -> Void) {
        guard let window = (download.webView?.window ?? webView.window) else { return completionHandler(nil) }
        FilePanels.chooseDestination(for: window, name: suggestedFilename) { file in
            // The user agreed to replace it in the save panel; WebKit itself never does.
            if let file { try? FileManager.default.removeItem(at: file) }
            completionHandler(file)
        }
    }

    func downloadDidFinish(_ download: WKDownload) { onNotice("The download is finished.") }

    func download(_ download: WKDownload, didFailWithError error: any Error, resumeData: Data?) {
        guard (error as NSError).code != NSURLErrorCancelled else { return }
        onNotice("The download failed: \(error.localizedDescription)")
    }
}
