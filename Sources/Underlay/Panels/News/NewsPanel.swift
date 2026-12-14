import AppKit
import SwiftUI
import UnderlayCore

/// A few headlines from chosen sources.
final class NewsPanel: PanelContent {
    static let isBuilt = true

    let view: NSView
    var takesLetters: Bool { state.isChoosing }
    private let model: NewsModel
    private let state = NewsViewState()
    private let overlay: OverlayState
    private var refreshing: Task<Void, Never>?

    init(context: PanelContext) {
        model = NewsModel(transport: context.isDemo ? DemoNews() as any HTTPTransport : URLSession.underlay, defaults: context.isDemo ? nil : .standard)
        overlay = context.overlay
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

    func focus() { state.focusRequests += 1 }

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
    }

    func shutDown() { didHide() }
}

@MainActor @Observable
final class NewsViewState {
    /// The user is picking sources.
    var isChoosing = false
    /// Goes up when the address field should get the keyboard.
    var focusRequests = 0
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
