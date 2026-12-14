import SwiftUI
import UnderlayCore

struct NewsView: View {
    let model: NewsModel
    @Bindable var state: NewsViewState
    let context: PanelContext

    private var overlay: OverlayState { context.overlay }

    var body: some View {
        VStack(spacing: 0) {
            PanelHeader(title: "News", overlay: overlay) {
                if !overlay.isFocusing, !model.sources.isEmpty {
                    Button { Task { await model.refresh(always: true) } } label: { Image(systemName: "arrow.clockwise") }
                        .disabled(model.isLoading)
                        .help(model.updated.map { "Look for newer ones. Last: \($0.formatted(AppSettings().geometry.dateStyle.hour().minute()))" } ?? "Look for newer ones")
                        .accessibilityLabel("Reload")
                    Button { state.isChoosing.toggle() } label: { Image(systemName: "checklist") }
                        .help("Choose sources")
                        .accessibilityLabel("Choose sources")
                }
            }
            content.frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    @ViewBuilder private var content: some View {
        if overlay.isFocusing {
            ContentUnavailableView("News Can Wait", systemImage: "timer", description: Text("You are in a work round. The headlines are back in the break."))
        } else if state.isChoosing || model.sources.isEmpty {
            NewsSources(model: model, state: state)
        } else {
            headlines
        }
    }

    private var headlines: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                ForEach(model.groups) { group in
                    VStack(alignment: .leading, spacing: 0) {
                        Text(group.source.name).font(.callout.weight(.semibold)).foregroundStyle(.secondary).padding(.horizontal, 10).padding(.bottom, 3)
                            .accessibilityAddTraits(.isHeader)
                        ForEach(group.headlines) { HeadlineRow(headline: $0, context: context) }
                        if let problem = group.problem {
                            Label(problem, systemImage: "exclamationmark.triangle").font(.caption).foregroundStyle(.secondary).padding(.horizontal, 10).padding(.top, 4)
                        } else if group.headlines.isEmpty {
                            Text(model.isLoading ? "Loading…" : "No headlines.").font(.callout).foregroundStyle(.tertiary).padding(.horizontal, 10).padding(.top, 4)
                        }
                    }
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 16)
            .frame(maxWidth: 820, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
    }
}

private struct HeadlineRow: View {
    let headline: Headline
    let context: PanelContext
    @State private var isHovered = false

    var body: some View {
        Button { context.showPage(headline.url) } label: {
            HStack(alignment: .firstTextBaseline, spacing: 14) {
                Text(headline.title).font(.title3).lineLimit(2).multilineTextAlignment(.leading)
                Spacer(minLength: 0)
                if let date = headline.date {
                    Text(date, format: .relative(presentation: .numeric, unitsStyle: .narrow)).font(.caption).foregroundStyle(.secondary).monospacedDigit().fixedSize()
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(RoundedRectangle(cornerRadius: 7).fill(.primary.opacity(isHovered ? 0.06 : 0)))
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .help(headline.url.host() ?? "")
        .contextMenu {
            Button("Open in Your Browser") {
                guard !context.isDemo else { return }
                context.showTranslucent()
                NSWorkspace.shared.open(headline.url)
            }
            Button("Copy Link") {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(headline.url.absoluteString, forType: .string)
            }
        }
    }
}

/// The sources to choose from, and a field for another one.
private struct NewsSources: View {
    let model: NewsModel
    let state: NewsViewState
    @State private var address = ""
    @FocusState private var isTyping: Bool

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Choose up to six sources").font(.title2.weight(.semibold))
                    Text("Nothing is loaded before that. Then a few headlines of each are here, looked up every four hours while you have the tab open.")
                        .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 210), spacing: 8)], spacing: 8) { ForEach(model.choices, content: choice) }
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
                    Button("Done") { state.isChoosing = false }.buttonStyle(.borderedProminent).disabled(model.sources.isEmpty)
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

    private func choice(_ source: NewsSource) -> some View {
        let isChosen = model.isChosen(source)
        return Button { Task { await model.toggle(source) } } label: {
            HStack(spacing: 8) {
                Image(systemName: isChosen ? "checkmark.circle.fill" : "circle").foregroundStyle(isChosen ? AnyShapeStyle(Color.accentColor) : AnyShapeStyle(.tertiary))
                Text(source.name).lineLimit(1)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .background(RoundedRectangle(cornerRadius: 8).fill(.primary.opacity(isChosen ? 0.1 : 0.05)))
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .disabled(!isChosen && model.isFull)
        .help(source.feed.host() ?? "")
        .accessibilityAddTraits(isChosen ? .isSelected : [])
    }

    private func add() {
        Task { if await model.add(address) { address = "" } }
    }
}
