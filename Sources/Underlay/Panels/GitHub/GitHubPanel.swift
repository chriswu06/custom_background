import AppKit
import SwiftUI
import UnderlayCore

/// The user's pull requests, builds and issues.
final class GitHubPanel: PanelContent {
    static let isBuilt = true

    let view: NSView
    private let model: GitHubModel
    private var refreshing: Task<Void, Never>?

    init(context: PanelContext) {
        model = context.isDemo ? GitHubModel { .demo } : GitHubModel { () async throws(GitHubProblem) in try await GitHubClient.installed.overview() }
        let hosting = NSHostingView(rootView: GitHubView(model: model, context: context))
        hosting.sizingOptions = []
        view = hosting
    }

    var takesLetters: Bool { false }

    /// Only while someone can see it. The model decides whether it is time to ask again.
    func didShow() {
        refreshing?.cancel()
        refreshing = Task { [model] in
            while !Task.isCancelled {
                await model.refresh()
                try? await Task.sleep(for: .seconds(20))
            }
        }
    }

    func didHide() {
        refreshing?.cancel()
        refreshing = nil
    }

    func shutDown() { didHide() }
}
