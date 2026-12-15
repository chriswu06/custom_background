import WebKit

/// Whether something in a web page takes typed text: a field, a text area, an editor, or a frame, whose inside can't be seen.
/// A page with only a map or a list in focus leaves ← and → to Underlay, which switches tabs with them.
/// The script runs in a world of its own: the page can't see it or send it anything.
@MainActor
final class PageTyping: NSObject, WKScriptMessageHandler {
    private static let name = "underlayTyping"
    private static let shared = PageTyping()
    /// What each page said last: whether its focused element takes text.
    private static let typing = NSMapTable<WKWebView, NSNumber>.weakToStrongObjects()

    static func add(to configuration: WKWebViewConfiguration) {
        let controller = configuration.userContentController
        controller.add(shared, contentWorld: .defaultClient, name: name)
        controller.addUserScript(WKUserScript(source: script, injectionTime: .atDocumentStart, forMainFrameOnly: true, in: .defaultClient))
    }

    /// Whether this page has a place to type in focus; nil for a page without the script, or before it has said.
    static func isTyping(in page: WKWebView) -> Bool? { typing.object(forKey: page)?.boolValue }

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        guard message.frameInfo.isMainFrame, let page = message.webView, let isTyping = message.body as? Bool else { return }
        Self.typing.setObject(NSNumber(value: isTyping), forKey: page)
    }

    private static let script = """
    (() => {
      const takesText = (element) => {
        while (element && element.shadowRoot && element.shadowRoot.activeElement) element = element.shadowRoot.activeElement;
        if (!element || element === document.body || element === document.documentElement) return false;
        if (element.isContentEditable) return true;
        const tag = element.tagName;
        if (tag === 'TEXTAREA' || tag === 'SELECT' || tag === 'IFRAME' || tag === 'FRAME' || tag === 'EMBED' || tag === 'OBJECT') return true;
        if (tag === 'INPUT') {
          const type = (element.getAttribute('type') || 'text').toLowerCase();
          return !['button', 'submit', 'reset', 'checkbox', 'radio', 'image', 'color', 'file', 'range', 'hidden'].includes(type);
        }
        const role = (element.getAttribute('role') || '').toLowerCase();
        return role === 'textbox' || role === 'combobox' || role === 'searchbox' || role === 'spinbutton' || role === 'slider';
      };
      let last = null;
      const tell = () => {
        const now = takesText(document.activeElement);
        if (now === last) return;
        last = now;
        window.webkit.messageHandlers.underlayTyping.postMessage(now);
      };
      // After the move: during focusout the old element still counts as focused.
      const soon = () => setTimeout(tell, 0);
      document.addEventListener('focusin', soon, true);
      document.addEventListener('focusout', soon, true);
      window.addEventListener('focus', soon, true);
      tell();
    })();
    """
}
