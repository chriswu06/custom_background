import SwiftUI
import UnderlayCore

struct ClaudeView: View {
    @Bindable var model: ClaudeModel

    var body: some View {
        VStack(spacing: 0) {
            PanelHeader(title: "Claude", overlay: model.overlay) {
                if model.part == .duet { SiteControls(model: model.duet) }
                controls
            }
            if model.part == .duet {
                SiteContent(model: model.duet)
            } else if model.isMissing {
                MissingClaudeView(openLink: model.openLink)
            } else {
                switch model.part {
                case .chat: ChatView(chat: model.chat, model: model)
                case .sessions: SessionsView(model: model)
                case .duet: EmptyView()
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    @ViewBuilder private var controls: some View {
        if model.part == .chat, !model.isMissing {
            Picker("Model", selection: Bindable(model.chat).model) {
                ForEach(ChatModel.allCases) { Text($0.title).tag($0) }
            }
            .labelsHidden()
            .fixedSize()
            .help("The model that answers the next message")
            Button(action: newChat) { Image(systemName: "square.and.pencil") }
                .help("New Chat")
                .accessibilityLabel("New Chat")
                .disabled(model.chat.messages.isEmpty && !model.chat.isContinued)
        }
        Picker("Part", selection: $model.part) {
            ForEach(ClaudeModel.Part.allCases) { Text($0.rawValue).tag($0) }
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .fixedSize()
    }

    private func newChat() {
        model.chat.newChat()
        model.focus()
    }
}

private struct MissingClaudeView: View {
    let openLink: (URL) -> Void

    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: "sparkles").font(.largeTitle).foregroundStyle(.secondary)
            Text("Claude Code isn't installed").font(.headline)
            Text("This panel works through the claude command on your Mac. Install Claude Code, run claude once in a terminal to sign in, then come back here.")
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            Button("How to Install…") { openLink(ClaudeCommand.installPage) }
                .help(ClaudeCommand.installPage.absoluteString)
        }
        .frame(maxWidth: 380)
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
