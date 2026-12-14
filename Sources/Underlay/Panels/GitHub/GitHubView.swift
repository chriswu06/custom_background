import SwiftUI
import UnderlayCore

struct GitHubView: View {
    let model: GitHubModel
    @Bindable var state: GitHubViewState
    let context: PanelContext

    var body: some View {
        VStack(spacing: 0) {
            PanelHeader(title: "GitHub", overlay: context.overlay) {
                if state.part == .website { SiteControls(model: state.site) } else { refresh }
                Picker("Part", selection: $state.part) {
                    ForEach(GitHubViewState.Part.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .fixedSize()
            }
            if state.part == .website { SiteContent(model: state.site) } else { overview }
        }
    }

    @ViewBuilder private var refresh: some View {
        if model.isLoading, model.overview != nil { ProgressView().controlSize(.small) }
        Button { Task { await model.refresh(always: true) } } label: { Image(systemName: "arrow.clockwise") }
            .disabled(model.isLoading)
            .help("Refresh")
            .accessibilityLabel("Refresh")
    }

    private var overview: some View {
        VStack(spacing: 0) {
            if model.overview != nil, case .failed(let reason) = model.problem { ErrorBannerView(message: reason, dismiss: model.dismissProblem) }
            content.frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    @ViewBuilder private var content: some View {
        if let overview = model.overview {
            if overview.isEmpty {
                ContentUnavailableView("Nothing Open", systemImage: "checkmark.circle",
                                       description: Text("\(overview.login) has no open pull requests, issues or builds."))
            } else {
                list(overview)
            }
        } else {
            switch model.problem {
            case .noTool: help("GitHub’s Tool Is Missing", "This tab asks GitHub through its command line tool. Install it in the Terminal tab, then sign in:", "brew install gh && gh auth login")
            case .signedOut: help("Not Signed In", "Sign in to GitHub’s command line tool in the Terminal tab:", "gh auth login")
            case .failed(let reason): 
                ContentUnavailableView {
                    Label("GitHub Didn’t Answer", systemImage: "wifi.exclamationmark")
                } description: {
                    Text("\(reason)\nUnderlay asks again by itself.")
                } actions: {
                    Button("Try Now") { Task { await model.refresh(always: true) } }.disabled(model.isLoading)
                    Button("Open GitHub") { state.part = .website }
                }
            case nil: ProgressView().controlSize(.small)
            }
        }
    }

    private func help(_ title: String, _ text: String, _ command: String) -> some View {
        ContentUnavailableView {
            Label(title, systemImage: "arrow.triangle.pull")
        } description: {
            Text(text)
            Text(command).font(.body.monospaced()).textSelection(.enabled).foregroundStyle(.primary)
        } actions: {
            if context.overlay.panels.contains(.terminal) { Button("Go to Terminal") { context.show(.terminal) } }
        }
    }

    private func list(_ overview: GitHubOverview) -> some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 1) {
                items("Waiting for your review", overview.reviews, symbol: "eye")
                items("Your pull requests", overview.pulls, symbol: "arrow.triangle.pull")
                if !overview.builds.isEmpty {
                    title("Builds", overview.builds.count)
                    ForEach(overview.builds) { build in
                        GitHubRow(title: build.repository, detail: "\(build.branch) · \(build.commit)", date: build.date, url: build.url, symbol: nil,
                                  checks: build.checks, context: context, show: state.open)
                    }
                }
                items("Issues", overview.issues, symbol: "smallcircle.filled.circle")
            }
            .padding(8)
            .inColumn()
        }
    }

    @ViewBuilder private func items(_ name: String, _ items: [GitHubItem], symbol: String) -> some View {
        if !items.isEmpty {
            title(name, items.count)
            ForEach(items) { item in
                GitHubRow(title: item.title, detail: item.reference, date: item.updated, url: item.url, symbol: symbol, isDraft: item.isDraft,
                          review: item.review, checks: item.checks, context: context, show: state.open)
            }
        }
    }

    private func title(_ text: String, _ count: Int) -> some View {
        HStack(spacing: 6) {
            Text(text).fontWeight(.semibold)
            Text("\(count)").monospacedDigit().foregroundStyle(.tertiary)
        }
        .font(.callout).foregroundStyle(.secondary).padding(.horizontal, 8).padding(.top, 10).padding(.bottom, 3)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }
}

private struct GitHubRow: View {
    let title: String
    let detail: String
    let date: Date
    let url: URL
    /// Nil for a build, which has the state of its checks there.
    let symbol: String?
    var isDraft = false
    var review: GitHubReview?
    var checks: GitHubChecks?
    let context: PanelContext
    let show: (URL) -> Void
    @State private var isHovered = false

    var body: some View {
        Button { show(url) } label: {
            HStack(spacing: 10) {
                Group {
                    if let symbol { Image(systemName: symbol).foregroundStyle(isDraft ? AnyShapeStyle(.tertiary) : AnyShapeStyle(.secondary)) } else { mark }
                }
                .frame(width: 20)
                VStack(alignment: .leading, spacing: 1) {
                    Text(title).lineLimit(1).truncationMode(.tail)
                    Text(detail).font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                }
                Spacer(minLength: 8)
                if isDraft { tag("Draft", .secondary) }
                switch review {
                case .approved: tag("Approved", .green)
                case .changesRequested: tag("Changes requested", .orange)
                case nil: EmptyView()
                }
                if symbol != nil { mark }
                Text(date, format: .relative(presentation: .numeric, unitsStyle: .narrow)).font(.caption).foregroundStyle(.secondary).monospacedDigit()
                    .frame(minWidth: 56, alignment: .trailing)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .background(RoundedRectangle(cornerRadius: 7).fill(.primary.opacity(isHovered ? 0.06 : 0)))
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .help(url.absoluteString)
        .contextMenu {
            Button("Open in Your Browser", action: openOutside)
            if context.overlay.panels.contains(.browser) { Button("Open in the Browser Tab") { context.showPage(url) } }
            Button("Copy Link") {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(url.absoluteString, forType: .string)
            }
        }
    }

    @ViewBuilder private var mark: some View {
        switch checks {
        case .passed: Image(systemName: "checkmark.circle.fill").foregroundStyle(.green).help("Checks passed").accessibilityLabel("Checks passed")
        case .running: Image(systemName: "clock.fill").foregroundStyle(.yellow).help("Checks are running").accessibilityLabel("Checks are running")
        case .failed: Image(systemName: "xmark.circle.fill").foregroundStyle(.red).help("Checks failed").accessibilityLabel("Checks failed")
        case nil: EmptyView()
        }
    }

    private func tag(_ text: String, _ color: Color) -> some View {
        Text(text).font(.caption).padding(.horizontal, 6).padding(.vertical, 2).foregroundStyle(color).background(color.opacity(0.15), in: .capsule).fixedSize()
    }

    private func openOutside() {
        guard !context.isDemo else { return }
        context.showTranslucent()
        NSWorkspace.shared.open(url)
    }
}
