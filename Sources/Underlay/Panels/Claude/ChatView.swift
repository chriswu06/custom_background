import SwiftUI
import UnderlayCore

struct ChatView: View {
    let chat: ClaudeChat
    let model: ClaudeModel

    private static let width: CGFloat = 720

    var body: some View {
        VStack(spacing: 0) {
            if chat.messages.isEmpty { start } else { conversation }
            composer
        }
    }

    // MARK: Messages

    private var start: some View {
        VStack(spacing: 10) {
            if chat.isContinued {
                Text("Your last chat goes on").font(.headline)
                Text("Claude still knows it, but its earlier messages can't be shown here.").foregroundStyle(.secondary)
            } else {
                Text("Ask Claude").font(.headline)
                Text("It answers through your own Claude Code. It has no tools here, so it can't see your files or the web.")
                    .foregroundStyle(.secondary)
                if chat.canContinueLast { Button("Continue Last Chat", action: continueLast) }
            }
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: 380)
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var conversation: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if chat.isContinued {
                    Text("This goes on from an earlier chat, whose messages can't be shown here.")
                        .font(.callout).foregroundStyle(.secondary).frame(maxWidth: .infinity)
                }
                ForEach(chat.messages) { MessageView(message: $0, openLink: model.openLink) }
                status
                if let problem = chat.problem {
                    ProblemView(problem: problem, retry: chat.retry,
                                showSessions: problem == .notSignedIn ? { model.part = .sessions } : nil)
                }
            }
            .frame(maxWidth: Self.width, alignment: .leading)
            .padding(.horizontal, 20)
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity)
            .background(ScrollFollower(restart: chat.messages.last(where: \.isFromUser)?.id))
        }
    }

    @ViewBuilder private var status: some View {
        switch chat.activity {
        case .idle, .answering: EmptyView()
        case .waiting: waiting("Waiting for Claude…")
        case .retrying(let attempt, let count, let isOffline):
            waiting((isOffline ? "No connection." : "Claude is busy.") + " Trying again, \(attempt) of \(count)…")
        }
    }

    private func waiting(_ text: String) -> some View {
        HStack(spacing: 8) {
            ProgressView().controlSize(.small)
            Text(chat.isStopping ? "Stopping…" : text).foregroundStyle(.secondary)
        }
    }

    // MARK: Writing

    private var composer: some View {
        HStack(alignment: .bottom, spacing: 8) {
            ChatInput(text: Bindable(chat).draft, placeholder: "Message", submit: chat.send) { model.input = $0 }
                .padding(.horizontal, 10)
                .padding(.vertical, 7)
                .background(.background.opacity(0.5), in: .rect(cornerRadius: 10))
                .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(.separator))
            if chat.activity == .idle {
                roundButton("arrow.up.circle.fill", "Send", isOn: chat.canSend, action: chat.send)
            } else {
                roundButton("stop.circle.fill", "Stop", isOn: !chat.isStopping, action: chat.stop)
            }
        }
        .frame(maxWidth: Self.width)
        .padding(.horizontal, 20)
        .padding(.top, 8)
        .padding(.bottom, 14)
    }

    private func roundButton(_ symbol: String, _ title: String, isOn: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) { Image(systemName: symbol).font(.system(size: 24)) }
            .buttonStyle(.borderless)
            .foregroundStyle(isOn ? AnyShapeStyle(.tint) : AnyShapeStyle(.tertiary))
            .disabled(!isOn)
            .help(title)
            .accessibilityLabel(title)
            .padding(.bottom, 3)
    }

    private func continueLast() {
        chat.continueLast()
        model.focus()
    }
}

private struct MessageView: View {
    let message: ClaudeChat.Message
    let openLink: (URL) -> Void

    var body: some View {
        if message.isFromUser {
            Text(message.text)
                .textSelection(.enabled)
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(Color.accentColor.opacity(0.18), in: .rect(cornerRadius: 12))
                .padding(.leading, 60)
                .frame(maxWidth: .infinity, alignment: .trailing)
                .accessibilityLabel("You: \(message.text)")
        } else {
            VStack(alignment: .leading, spacing: 6) {
                MarkdownView(text: message.text, openLink: openLink)
                if message.isStopped { Text("Stopped").font(.callout).foregroundStyle(.secondary) }
            }
            .opacity(message.isUnfinished ? 0.6 : 1)
            .accessibilityElement(children: .contain)
            .accessibilityLabel("Claude")
        }
    }
}

private struct ProblemView: View {
    let problem: ChatProblem
    let retry: () -> Void
    let showSessions: (() -> Void)?

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.yellow)
            VStack(alignment: .leading, spacing: 4) {
                Text(problem.title).fontWeight(.semibold)
                Text(problem.advice).foregroundStyle(.secondary).textSelection(.enabled)
                HStack {
                    Button("Try Again", action: retry)
                    if let showSessions { Button("Show Sessions", action: showSessions) }
                }
                .padding(.top, 4)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.quaternary.opacity(0.5), in: .rect(cornerRadius: 10))
    }
}
