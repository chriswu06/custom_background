import SwiftUI
import WebKit

/// What the demo shows in place of VS Code: a made-up page that looks like an editor and can be typed in.
struct VSCodeDemoPage: NSViewRepresentable {
    let model: VSCodeModel

    func makeNSView(context: Context) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        let view = WKWebView(frame: .zero, configuration: configuration)
        view.setAccessibilityLabel("VS Code editor")
        view.loadHTMLString(Self.html, baseURL: nil)
        model.webView = view
        return view
    }

    func updateNSView(_ view: WKWebView, context: Context) {}

    private static let html = """
        <!DOCTYPE html><meta charset="utf-8"><style>
        :root { color-scheme: light dark; --bg: light-dark(#fff, #1f1f1f); --side: light-dark(#f6f6f6, #181818); --line: light-dark(#e2e2e2, #2d2d2d);
                --text: light-dark(#333, #ccc); --dim: light-dark(#767676, #8a8a8a); --key: light-dark(#a400b8, #c586c0); --type: light-dark(#1b6f8a, #4ec9b0);
                --str: light-dark(#a31515, #ce9178); --note: light-dark(#007000, #6a9955); --accent: light-dark(#005fb8, #0078d4); }
        * { box-sizing: border-box } html, body { height: 100%; margin: 0 }
        body { display: grid; grid-template: 1fr 22px / 200px 1fr; background: var(--bg); color: var(--text); font: 13px system-ui; cursor: default; user-select: none }
        nav { background: var(--side); border-right: 1px solid var(--line); padding: 10px 0 } nav b { display: block; font-size: 11px; color: var(--dim); padding: 0 14px 8px }
        nav div { padding: 3px 14px 3px 22px } nav .in { padding-left: 38px } nav .open { background: light-dark(#e4e6f1, #37373d) }
        main { display: flex; flex-direction: column; min-width: 0 } .tabs { background: var(--side); border-bottom: 1px solid var(--line); display: flex }
        .tabs span { padding: 8px 16px; border-right: 1px solid var(--line); color: var(--dim) } .tabs .open { background: var(--bg); color: var(--text); box-shadow: inset 0 1px var(--accent) }
        pre { flex: 1; margin: 0; padding: 12px 18px; font: 13px/1.55 ui-monospace, Menlo; overflow: auto; outline: 0; user-select: text; cursor: text; white-space: pre }
        i { font-style: normal; color: var(--key) } u { text-decoration: none; color: var(--type) } s { text-decoration: none; color: var(--str) } em { color: var(--note); font-style: normal }
        footer { grid-column: 1 / 3; background: var(--accent); color: #fff; font-size: 12px; line-height: 22px; padding: 0 12px; display: flex; justify-content: space-between }
        </style>
        <nav><b>GARDEN</b><div>Sources</div><div class="in open">Plant.swift</div><div class="in">Watering.swift</div><div>Package.swift</div><div>README.md</div></nav>
        <main><div class="tabs"><span class="open">Plant.swift</span><span>README.md</span></div>
        <pre contenteditable="plaintext-only" spellcheck="false"><em>/// Something that grows on the balcony.</em>
        <i>struct</i> <u>Plant</u> {
            <i>let</i> name: <u>String</u>
            <i>var</i> lastWatered: <u>Date</u>

            <i>func</i> isThirsty(now: <u>Date</u>) -> <u>Bool</u> {
                now.timeIntervalSince(lastWatered) > <u>Watering</u>.pause
            }
        }

        <i>let</i> basil = <u>Plant</u>(name: <s>"Basil"</s>, lastWatered: .now)
        </pre></main>
        <footer><span>main</span><span>Demo · Swift</span></footer>
        """
}
