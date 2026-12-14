import AppKit
import SwiftUI
import UnderlayCore

/// What is open for the user, and all of GitHub on its own page.
final class GitHubPanel: PanelContent {
    static let isBuilt = true

    let view: NSView
    private let model: GitHubModel
    private let state: GitHubViewState
    private var refreshing: Task<Void, Never>?

    init(context: PanelContext) {
        model = context.isDemo ? GitHubModel { .demo } : GitHubModel { () async throws(GitHubProblem) in try await GitHubClient.installed.overview() }
        state = GitHubViewState(context: context)
        let hosting = NSHostingView(rootView: GitHubView(model: model, state: state, context: context))
        hosting.sizingOptions = []
        view = hosting
    }

    var takesLetters: Bool { state.part == .website }

    func focus() {
        guard state.part == .website, let page = state.site.page?.webView ?? state.site.demoView, page.window != nil else { return }
        page.window?.makeFirstResponder(page)
    }

    static func settingsView(context: PanelContext) -> AnyView? { AnyView(SiteSettingsView(model: context.isDemo ? .githubDemo : .github)) }

    /// Only while someone can see it. The model decides whether it is time to ask again.
    func didShow() {
        state.isOnScreen = true
        refreshing?.cancel()
        refreshing = Task { [model] in
            while !Task.isCancelled {
                await model.refresh()
                try? await Task.sleep(for: .seconds(20))
            }
        }
    }

    func didHide() {
        state.isOnScreen = false
        refreshing?.cancel()
        refreshing = nil
    }

    func shutDown() {
        didHide()
        state.site.shutDown()
    }
}

@MainActor @Observable
final class GitHubViewState {
    enum Part: String, CaseIterable, Identifiable {
        case overview = "Overview", website = "GitHub"
        var id: Self { self }
    }

    let site: SiteModel
    var part: Part {
        didSet {
            defaults?.set(part.rawValue, forKey: Self.key)
            loadIfNeeded()
        }
    }
    @ObservationIgnored var isOnScreen = false { didSet { loadIfNeeded() } }
    @ObservationIgnored private let defaults: UserDefaults?
    private static let key = "github.part"

    init(context: PanelContext) {
        site = context.isDemo ? .githubDemo : .github
        site.context = context
        defaults = context.isDemo ? nil : .standard
        part = defaults?.string(forKey: Self.key).flatMap(Part.init) ?? .overview
    }

    /// A page of GitHub, in the tab.
    func open(_ url: URL) {
        part = .website
        site.show(url)
    }

    private func loadIfNeeded() { if isOnScreen, part == .website { site.load() } }
}
