import AppKit
import SwiftUI
import UnderlayCore

/// A few headlines from chosen sources.
final class NewsPanel: PanelContent {
    static let isBuilt = true

    let view: NSView
    var takesLetters: Bool { state.isChoosing }
    private let model: NewsModel
    private let state: NewsViewState
    private let overlay: OverlayState
    private var refreshing: Task<Void, Never>?

    init(context: PanelContext) {
        model = NewsModel(transport: context.isDemo ? DemoNews() as any HTTPTransport : URLSession.underlay, defaults: context.isDemo ? nil : .standard)
        overlay = context.overlay
        state = NewsViewState(reader: NewsReader(context: context))
        if context.isDemo {
            Task { [model, state] in
                for source in DemoNews.sources { await model.toggle(source) }
                state.isChoosing = false
            }
        }
        let hosting = NSHostingView(rootView: NewsView(model: model, state: state, context: context))
        hosting.sizingOptions = []
        view = hosting
    }

    func focus() {
        if let page = state.reader.page?.webView { page.window?.makeFirstResponder(page) } else { state.focusRequests += 1 }
    }

    /// Esc goes from a story back to the headlines, and from the choice of sources too.
    func handleKey(_ event: NSEvent) -> Bool {
        guard event.keyCode == 53 else { return false }
        if state.reader.address != nil { state.reader.close() } else if state.isChoosing, !model.isEmpty { state.isChoosing = false } else { return false }
        return true
    }

    /// Only while someone can see it. The model decides whether it is time to ask again.
    func didShow() {
        refreshing?.cancel()
        refreshing = Task { [model, overlay] in
            while !Task.isCancelled {
                if !overlay.isFocusing { await model.refresh() }
                try? await Task.sleep(for: .seconds(30))
            }
        }
    }

    func didHide() {
        refreshing?.cancel()
        refreshing = nil
        state.isChoosing = false
        // The story is still there next time, but silent.
        state.reader.page?.webView.pauseAllMediaPlayback()
    }

    func shutDown() {
        didHide()
        state.reader.close()
    }
}

@MainActor @Observable
final class NewsViewState {
    let reader: NewsReader
    /// The topic or source whose stories are all shown; nil for a few of each.
    var group: String?
    /// The user is picking sources.
    var isChoosing = false
    /// Goes up when the address field should get the keyboard.
    var focusRequests = 0

    init(reader: NewsReader) { self.reader = reader }
}

/// The story that is open in the tab. It shares sign-ins and cookies with the Browser tab, and so does deleting them.
@MainActor @Observable
final class NewsReader {
    private(set) var address: URL?
    private(set) var page: BrowserPage?
    private(set) var host: String?
    private(set) var canGoBack = false
    private(set) var isLoading = false
    private(set) var failure: String?
    var notice: String?
    @ObservationIgnored private let context: PanelContext

    init(context: PanelContext) { self.context = context }

    func open(_ url: URL) {
        close()
        let page = BrowserPage(dataStore: context.isDemo ? .nonPersistent() : BrowserModel.dataStore)
        page.onLeave = { [weak self] in self?.openOutside($0) }
        page.onNotice = { [weak self] in self?.notice = $0 }
        page.onFailure = { [weak self] in self?.failure = $0 }
        page.onChange = { [weak self] in self?.update() }
        (self.page, address) = (page, url)
        load(url)
    }

    func close() {
        page?.close()
        (page, address, host, failure, notice) = (nil, nil, nil, nil, nil)
        (canGoBack, isLoading) = (false, false)
    }

    func goBack() { page?.webView.goBack() }

    func retry() {
        failure = nil
        if let address { load(address) }
    }

    /// Front would cover the browser.
    func openOutside(_ url: URL? = nil) {
        guard !context.isDemo, let url = url ?? page?.webView.url ?? address else { return }
        context.showTranslucent()
        NSWorkspace.shared.open(url)
    }

    private func load(_ url: URL) {
        if context.isDemo { page?.webView.loadHTMLString(Self.demoStory, baseURL: url) } else { page?.webView.load(URLRequest(url: url)) }
    }

    private func update() {
        let view = page?.webView
        host = view?.url?.host()
        canGoBack = view?.canGoBack ?? false
        isLoading = view?.isLoading ?? false
    }

    private static let demoStory = """
        <!DOCTYPE html><meta charset="utf-8"><title>Demo</title><style>:root { color-scheme: light dark }
        body { font: 18px/1.65 ui-serif, Georgia, serif; max-width: 640px; margin: 48px auto; padding: 0 24px } h1 { font-size: 34px; line-height: 1.2 } small { color: GrayText }</style>
        <small>Harbor Post</small><h1>New footbridge opens at the old harbor</h1><p>Walkers can cross the basin again from this morning. The demo shows this page for every story and loads nothing.</p>
        <p>The old bridge was closed in spring. Its planks are now benches along the pier, next to the stop of the ferry.</p>
        """
}

/// Answers like the sources' servers, with made-up stories.
private struct DemoNews: HTTPTransport {
    static let sources = ["Harbor Post", "The Daily Loom", "Tide Report"].enumerated().map { NewsSource(name: $1, feed: URL(string: "https://demo.invalid/\($0)")!) }
    private static let stories = [
        ["New footbridge opens at the old harbor", "Ferry line adds a late boat on weekends", "Library extends its winter hours", "School choir wins the county prize", "Bakery on Pier Street turns one hundred"],
        ["Why everyone is mending sweaters again", "A museum for buttons finds a home", "The quiet return of the corner repair shop", "How a village saved its only cinema", "Five parks to see in the snow"],
        ["Calm seas until Thursday", "Highest tide of the year on Saturday morning", "Seals are back on the north sandbank", "Fog likely around the lighthouse", "Water at six degrees"],
    ]

    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let url = request.url!, number = Int(url.lastPathComponent) ?? 0
        let items = Self.stories[number % 3].enumerated().map { index, title in
            let date = Date.now.addingTimeInterval(-Double(index * 5 + number + 1) * 1500).formatted(.iso8601)
            return "<entry><title>\(title)</title><link href=\"https://demo.invalid/\(number)/\(index)\"/><updated>\(date)</updated></entry>"
        }
        return (Data("<feed><title>Demo</title>\(items.joined())</feed>".utf8), HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!)
    }
}
