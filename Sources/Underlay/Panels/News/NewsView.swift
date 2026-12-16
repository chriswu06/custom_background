import SwiftUI
import UnderlayCore

struct NewsView: View {
    let model: NewsModel
    @Bindable var state: NewsViewState
    let context: PanelContext

    private var overlay: OverlayState { context.overlay }
    private var isReading: Bool { state.reader.address != nil }

    var body: some View {
        VStack(spacing: 0) {
            PanelHeader(title: "News", overlay: overlay) {
                if !overlay.isFocusing, !model.isEmpty, !isReading {
                    Button { Task { await model.refresh(always: true) } } label: { Image(systemName: "arrow.clockwise") }
                        .disabled(model.isLoading)
                        .help(model.updated.map { "Look for newer ones. Last: \($0.formatted(AppSettings().geometry.dateStyle.hour().minute()))" } ?? "Look for newer ones")
                        .accessibilityLabel("Reload")
                    if !state.isChoosing {
                        Button { state.isChoosing = true } label: { Label("Topics & Sources", systemImage: "plus.circle").labelStyle(.titleAndIcon) }
                            .help("Choose topics and sources")
                    }
                }
            }
            content.frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    @ViewBuilder private var content: some View {
        if overlay.isFocusing {
            NewsCanWait()
        } else if isReading {
            NewsArticle(reader: state.reader, overlay: overlay)
        } else if state.isChoosing || model.isEmpty {
            NewsSources(model: model, state: state)
        } else {
            VStack(spacing: 0) {
                if model.groups.count > 1 { chips }
                if let group = model.groups.first(where: { $0.id == state.group }) { feed(of: group) } else { overview }
            }
        }
    }

    // MARK: The list

    private var chips: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 6) {
                chip("All", isOn: !model.groups.contains { $0.id == state.group }) { state.group = nil }
                ForEach(model.groups) { group in chip(group.title, isOn: state.group == group.id) { state.group = group.id } }
            }
            .padding(.horizontal, PanelMetrics.contentInset)
            .padding(.vertical, 8)
        }
        .scrollIndicators(.never)
        // Over the headlines, not at the window's edge.
        .inColumn(PanelMetrics.readingWidth + PanelMetrics.contentInset * 2)
    }

    private func chip(_ title: String, isOn: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).font(.callout.weight(isOn ? .semibold : .regular)).padding(.horizontal, 12).padding(.vertical, 5)
                .foregroundStyle(isOn ? AnyShapeStyle(.white) : AnyShapeStyle(.primary))
                .background(isOn ? AnyShapeStyle(PanelID.news.tint) : AnyShapeStyle(.primary.opacity(0.07)), in: .capsule)
                .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }

    private var overview: some View {
        list {
            ForEach(model.groups) { group in
                VStack(alignment: .leading, spacing: 0) {
                    // A section of a paper: its name over a rule in the tab's red.
                    HStack(alignment: .firstTextBaseline) {
                        Text(group.title).font(.sectionTitle).accessibilityAddTraits(.isHeader)
                        Spacer()
                        Button("More") { state.group = group.id }.buttonStyle(.plain).font(.callout).foregroundStyle(.secondary)
                            .accessibilityLabel("More from \(group.title)")
                    }
                    .padding(.horizontal, 10).padding(.bottom, 6)
                    Rectangle().fill(PanelID.news.tint.opacity(0.7)).frame(height: 1.5).padding(.horizontal, 10).padding(.bottom, 4)
                    stories(group.stories, of: group)
                }
            }
        }
    }

    private func feed(of group: NewsModel.Group) -> some View {
        list { LazyVStack(alignment: .leading, spacing: 0) { stories(model.stories(in: group.id), of: group) } }.id(group.id)
    }

    private func list(@ViewBuilder _ content: () -> some View) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22, content: content)
                // Rows draw their hover 10 points out, so that their text lines up with the title.
                .padding(.horizontal, PanelMetrics.contentInset - 10)
                .padding(.vertical, 12)
                .inColumn(PanelMetrics.readingWidth + PanelMetrics.contentInset * 2)
        }
    }

    @ViewBuilder private func stories(_ stories: [NewsModel.Story], of group: NewsModel.Group) -> some View {
        ForEach(stories) { HeadlineRow(story: $0, showsSource: group.isMixed, context: context, read: state.reader.open) }
        if let problem = group.problem {
            Label(problem, systemImage: "exclamationmark.triangle").font(.meta).foregroundStyle(.secondary).padding(.horizontal, 10).padding(.top, 4)
        } else if stories.isEmpty {
            Text(model.isLoading ? "Loading…" : "No headlines.").font(.callout).foregroundStyle(.tertiary).padding(.horizontal, 10).padding(.top, 4)
        }
    }
}

private struct HeadlineRow: View {
    let story: NewsModel.Story
    let showsSource: Bool
    let context: PanelContext
    let read: (URL) -> Void
    @State private var isHovered = false

    private var url: URL { story.headline.url }

    var body: some View {
        Button { read(url) } label: {
            HStack(alignment: .firstTextBaseline, spacing: 14) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(story.headline.title).font(.reading(16, weight: .medium)).lineLimit(2).multilineTextAlignment(.leading)
                    if showsSource { Text(story.source).font(.meta).foregroundStyle(.secondary) }
                }
                Spacer(minLength: 0)
                if let date = story.headline.date {
                    Text(date, format: .relative(presentation: .numeric, unitsStyle: .narrow)).font(.meta).foregroundStyle(.secondary).monospacedDigit().fixedSize()
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(RoundedRectangle(cornerRadius: 7).fill(.primary.opacity(isHovered ? 0.06 : 0)))
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .help(url.host() ?? "")
        .contextMenu {
            if context.overlay.panels.contains(.browser) { Button("Open in the Browser Tab") { context.showPage(url) } }
            Button("Open in Your Browser") {
                guard !context.isDemo else { return }
                context.showTranslucent()
                NSWorkspace.shared.open(url)
            }
            Button("Copy Link") {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(url.absoluteString, forType: .string)
            }
        }
    }
}

/// One story on its own page, with the way back to the headlines.
private struct NewsArticle: View {
    let reader: NewsReader
    let overlay: OverlayState

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Button(action: reader.close) { Label("Headlines", systemImage: "chevron.left").labelStyle(.titleAndIcon) }
                    .keyboardShortcut("[", modifiers: .command)
                    .help("Back to the headlines (⌘[ or Esc)")
                if reader.canGoBack {
                    Button(action: reader.goBack) { Image(systemName: "arrow.uturn.backward") }.help("Back to the page before").accessibilityLabel("Back to the page before")
                }
                Spacer()
                if let host = reader.host { Label(host, systemImage: "lock.fill").foregroundStyle(.secondary).lineLimit(1) }
                if reader.isLoading { ProgressView().controlSize(.small) }
                Button { reader.openOutside() } label: { Image(systemName: "safari") }.help("Open in Your Browser").accessibilityLabel("Open in Your Browser")
            }
            .font(.callout)
            .buttonStyle(.borderless)
            .opacity(overlay.isInteractive ? 1 : 0)
            .padding(.horizontal, PanelMetrics.sidePadding + 4)
            .padding(.vertical, 6)
            if let notice = reader.notice { PanelNoticeRow(text: notice) { reader.notice = nil } }
            if let failure = reader.failure {
                ContentUnavailableView {
                    Label("The Page Could Not Be Loaded", systemImage: "wifi.exclamationmark")
                } description: {
                    Text(failure)
                } actions: {
                    Button("Try Again", action: reader.retry)
                }
            } else if let page = reader.page {
                WebPageView(page: page.stack).id(ObjectIdentifier(page))
            }
        }
    }
}

/// The topics and sources to choose from, and a field for another one.
private struct NewsSources: View {
    let model: NewsModel
    let state: NewsViewState
    @State private var address = ""
    @FocusState private var isTyping: Bool

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("What do you want to read about?").font(.stateTitle)
                    Text("Up to twelve topics and sources. Nothing is loaded before that. Then their headlines are here, looked up every four hours while you have the tab open.")
                        .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
                heading("Topics", "Each mixes several sources")
                grid {
                    ForEach(NewsTopic.all) { topic in
                        choice(topic.name, symbol: topic.symbolName, isChosen: model.isChosen(topic), help: topic.sources.map(\.name).formatted(.list(type: .and))) {
                            await model.toggle(topic)
                        }
                    }
                }
                heading("Single sources", nil)
                grid {
                    ForEach(model.choices) { source in
                        choice(source.name, symbol: nil, isChosen: model.isChosen(source), help: source.feed.host() ?? "") { await model.toggle(source) }
                    }
                }
                HStack(spacing: 8) {
                    TextField("Another one: address of its feed or page", text: $address)
                        .textFieldStyle(.roundedBorder)
                        .focused($isTyping)
                        .onSubmit(add)
                    if model.isAdding { ProgressView().controlSize(.small) }
                    Button("Add", action: add).disabled(address.allSatisfy(\.isWhitespace) || model.isAdding || model.isFull)
                }
                if let problem = model.addProblem { Text(problem).font(.callout).foregroundStyle(.red) }
                HStack {
                    Spacer()
                    Button("Done") { state.isChoosing = false }.buttonStyle(.borderedProminent).keyboardShortcut(.defaultAction).disabled(model.isEmpty)
                }
            }
            .padding(20)
            .frame(maxWidth: 720)
            .frame(maxWidth: .infinity)
        }
        // The first choice must not close the page before the second.
        .onAppear { state.isChoosing = true }
        .onChange(of: state.focusRequests) { isTyping = true }
    }

    private func heading(_ title: String, _ note: String?) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(title).font(.headline)
            if let note { Text(note).font(.callout).foregroundStyle(.secondary) }
        }
        .padding(.top, 4)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }

    private func grid(@ViewBuilder _ content: () -> some View) -> some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 180), spacing: 8)], spacing: 8, content: content)
    }

    private func choice(_ name: String, symbol: String?, isChosen: Bool, help: String, toggle: @escaping () async -> Void) -> some View {
        Button { Task { await toggle() } } label: {
            HStack(spacing: 8) {
                if let symbol { Image(systemName: symbol).foregroundStyle(.secondary).frame(width: 20) }
                Text(name).lineLimit(1)
                Spacer(minLength: 0)
                Image(systemName: isChosen ? "checkmark.circle.fill" : "circle").foregroundStyle(isChosen ? AnyShapeStyle(Color.accentColor) : AnyShapeStyle(.tertiary))
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .glassCard(9, tint: isChosen ? .accentColor : .clear, isRaised: false)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .disabled(!isChosen && model.isFull)
        .help(help)
        .accessibilityAddTraits(isChosen ? .isSelected : [])
    }

    private func add() {
        Task { if await model.add(address) { address = "" } }
    }
}

/// During a work round: the paper, folded, until the break.
private struct NewsCanWait: View {
    var body: some View {
        VStack(spacing: 16) {
            Folded().frame(width: 120, height: 84).accessibilityHidden(true)
            VStack(spacing: 6) {
                Text("The headlines can wait").font(.stateTitle)
                Text("You're in a work round. They're back in the break.").foregroundStyle(.secondary)
            }
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    /// A folded paper: a masthead, a headline and columns, all as lines.
    private struct Folded: View {
        @Environment(\.colorScheme) private var scheme

        var body: some View {
            let paper = scheme == .dark ? Color(white: 0.24) : Color(white: 0.985)
            ZStack(alignment: .topLeading) {
                RoundedRectangle(cornerRadius: 3).fill(paper.opacity(0.8)).rotationEffect(.degrees(4)).offset(x: 6, y: 4)
                RoundedRectangle(cornerRadius: 3).fill(paper).shadow(color: .black.opacity(0.14), radius: 5, y: 3)
                VStack(alignment: .leading, spacing: 5) {
                    Capsule().fill(.primary.opacity(0.75)).frame(width: 62, height: 5)
                    Rectangle().fill(PanelID.news.tint).frame(height: 1.5)
                    Capsule().fill(.primary.opacity(0.4)).frame(width: 84, height: 4)
                    HStack(alignment: .top, spacing: 8) {
                        ForEach(0..<3, id: \.self) { column in
                            VStack(alignment: .leading, spacing: 4) {
                                ForEach(0..<4, id: \.self) { row in
                                    Capsule().fill(.primary.opacity(0.18)).frame(width: row == 3 ? 14 : 26, height: 2.5)
                                }
                            }
                        }
                    }
                    .padding(.top, 3)
                }
                .padding(12)
            }
        }
    }
}
