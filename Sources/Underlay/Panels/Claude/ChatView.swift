import SwiftUI
import UnderlayCore

struct ChatView: View {
    let chat: ClaudeChat
    let model: ClaudeModel

    private static let width: CGFloat = 720

    var body: some View {
        // One composer, which stays the same view when the first message moves it down, so that it keeps the keyboard.
        VStack(spacing: 0) {
            if chat.messages.isEmpty {
                Spacer(minLength: 16)
                greeting.padding(.bottom, 22)
            } else {
                conversation
            }
            composer
            if chat.messages.isEmpty {
                starters.padding(.top, 4)
                Spacer(minLength: 16)
                Spacer(minLength: 0)
            }
        }
    }

    // MARK: Messages

    /// As in Claude's own app: a greeting in a serif, over a large box to write in.
    @ViewBuilder private var greeting: some View {
        VStack(spacing: 10) {
            HStack(spacing: 14) {
                ClaudeSpark().fill(PanelID.claude.tint).frame(width: 32, height: 32).accessibilityHidden(true)
                Text(chat.isContinued ? "Your last chat goes on" : Self.hello(at: .now))
                    .font(.system(size: 32, weight: .regular, design: .serif))
                    .lineLimit(1).minimumScaleFactor(0.6)
            }
            if chat.isContinued {
                Text("Claude still knows it, but its earlier messages can't be shown here.").foregroundStyle(.secondary)
            }
        }
        .multilineTextAlignment(.center)
        .padding(.horizontal, 24)
        .frame(maxWidth: .infinity)
    }

    static func hello(at date: Date) -> String {
        let hour = Calendar.current.component(.hour, from: date)
        let part = switch hour { case 5..<12: "Good morning"; case 12..<17: "Good afternoon"; case 17..<23: "Good evening"; default: "Up late" }
        let name = firstName(NSFullUserName())
        return name.isEmpty ? part : "\(part), \(name)"
    }

    /// "Chris Wu" and "ChrisWu" both give "Chris".
    static func firstName(_ full: String) -> String {
        guard let word = full.split(separator: " ").first else { return "" }
        var name = ""
        for character in word {
            if character.isUppercase, let last = name.last, last.isLowercase { break }
            name.append(character)
        }
        return name
    }

    /// Ways to begin, below the box. Each one starts the message; nothing is sent until Return.
    private var starters: some View {
        VStack(spacing: 14) {
            HStack(spacing: 8) {
                ForEach(Self.starterList, id: \.title) { starter in
                    Button { begin(with: starter.text) } label: {
                        Label(starter.title, systemImage: starter.symbol)
                            .font(.callout)
                            .padding(.horizontal, 12).padding(.vertical, 6)
                            .background(Capsule().strokeBorder(.primary.opacity(0.14)))
                            .contentShape(.capsule)
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(.secondary)
                }
            }
            Text("Answers come from your own Claude Code, without its tools: here it can't see your files or the web.")
                .font(.caption).foregroundStyle(.tertiary)
            if chat.canContinueLast {
                Button("Continue your last chat", action: continueLast).buttonStyle(.link).font(.callout)
            }
        }
        .opacity(model.overlay.isInteractive ? 1 : 0)
        .padding(.horizontal, 20)
    }

    private static let starterList: [(title: String, symbol: String, text: String)] = [
        ("Explain code", "chevron.left.forwardslash.chevron.right", "Explain what this code does:\n\n"),
        ("Write", "pencil", "Help me write "),
        ("Think it through", "lightbulb", "Help me think through "),
        ("Plan my day", "list.bullet", "Help me plan my day. Here's what I have:\n"),
    ]

    private func begin(with text: String) {
        chat.draft = text
        model.focus()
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
        let isStarting = chat.messages.isEmpty
        return VStack(alignment: .leading, spacing: 10) {
            ChatInput(text: Bindable(chat).draft, placeholder: isStarting ? "How can I help you today?" : "Reply to Claude…",
                      submit: chat.send) { model.input = $0 }
            HStack(spacing: 8) {
                modelMenu
                Spacer(minLength: 0)
                if chat.activity == .idle {
                    sendButton("arrow.up", "Send", isOn: chat.canSend, action: chat.send)
                } else {
                    sendButton("stop.fill", "Stop", isOn: !chat.isStopping, action: chat.stop)
                }
            }
        }
        .padding(.horizontal, 14)
        .padding(.top, isStarting ? 14 : 11)
        .padding(.bottom, 10)
        .frame(minHeight: isStarting ? 104 : 0, alignment: .top)
        .background(ComposerBox())
        .frame(maxWidth: Self.width)
        .padding(.horizontal, 20)
        .padding(.top, 8)
        .padding(.bottom, isStarting ? 10 : 14)
        .animation(.smooth(duration: 0.3), value: isStarting)
    }

    /// The model for the next message, inside the box as in Claude's app.
    private var modelMenu: some View {
        Menu {
            ForEach(ChatModel.allCases) { choice in
                Button { chat.model = choice } label: {
                    if choice == chat.model { Label(choice.title, systemImage: "checkmark") } else { Text(choice.title) }
                }
            }
        } label: {
            // One text, so that the arrow stays after the name in a menu's label.
            (Text(chat.model.title) + Text(" ") + Text(Image(systemName: "chevron.down")).font(.system(size: 9, weight: .semibold)))
                .font(.callout)
                .foregroundStyle(.secondary)
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .help("The model that answers the next message")
        .accessibilityLabel("Model, \(chat.model.title)")
    }

    private func sendButton(_ symbol: String, _ title: String, isOn: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(.white)
                .frame(width: 30, height: 30)
                .background(PanelID.claude.tint.opacity(isOn ? 1 : 0.35), in: .rect(cornerRadius: 9, style: .continuous))
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .disabled(!isOn)
        .help(title)
        .accessibilityLabel(title)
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
                .background(.primary.opacity(0.07), in: .rect(cornerRadius: 16, style: .continuous))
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
        .glassCard(10)
    }
}

/// The box to write in: firmer than the glass around it, like a sheet of paper.
private struct ComposerBox: View {
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 18, style: .continuous), isDark = scheme == .dark
        shape.fill(isDark ? Color(white: 0.17).opacity(0.86) : Color.white.opacity(0.9))
            .overlay(shape.strokeBorder(.primary.opacity(isDark ? 0.14 : 0.1)))
            .shadow(color: .black.opacity(isDark ? 0.3 : 0.07), radius: 12, y: 4)
    }
}

/// A burst of uneven rays, drawn for this tab.
struct ClaudeSpark: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        let center = CGPoint(x: rect.midX, y: rect.midY), radius = min(rect.width, rect.height) / 2
        let lengths: [CGFloat] = [1, 0.74, 0.92, 0.7, 0.98, 0.78, 0.9, 0.72, 1, 0.76, 0.88, 0.7]
        for (index, length) in lengths.enumerated() {
            let angle = Double(index) / Double(lengths.count) * 2 * .pi + 0.08 * sin(Double(index) * 1.7)
            let tip = radius * length, base = radius * 0.11, end = radius * 0.05
            let along = CGVector(dx: cos(angle), dy: sin(angle)), across = CGVector(dx: -sin(angle), dy: cos(angle))
            func point(_ distance: CGFloat, _ side: CGFloat) -> CGPoint {
                CGPoint(x: center.x + along.dx * distance + across.dx * side, y: center.y + along.dy * distance + across.dy * side)
            }
            path.move(to: point(0, -base))
            path.addLine(to: point(tip - end, -end))
            path.addQuadCurve(to: point(tip - end, end), control: point(tip + end, 0))
            path.addLine(to: point(0, base))
            path.closeSubpath()
        }
        path.addEllipse(in: CGRect(x: center.x - radius * 0.14, y: center.y - radius * 0.14, width: radius * 0.28, height: radius * 0.28))
        return path
    }
}
