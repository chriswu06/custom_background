import AppKit
import ImageIO
import SwiftUI
import UnderlayCore

/// The open conversation and the field to answer in.
struct ConversationView: View {
    @Bindable var model: MessagesModel
    let input: MessagesPanel.InputHolder
    let context: PanelContext
    let openMessages: () -> Void

    var body: some View {
        if let conversation = model.open {
            VStack(spacing: 0) {
                Text(model.title(conversation)).font(.headline).lineLimit(1).padding(.vertical, 6)
                    .help(conversation.people.map(model.names.title).joined(separator: "\n"))
                if let problem = model.changeProblem { ErrorBannerView(message: problem.advice, dismiss: model.dismissProblem) }
                if let problem = model.problem { ErrorBannerView(message: problem.advice, dismiss: model.dismissProblem) }
                if let messages = model.messages { texts(messages, conversation) } else { Spacer() }
                composer(conversation)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            ContentUnavailableView("Choose a Conversation", systemImage: "message", description: Text("Use the list, or ↑ and ↓."))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    // MARK: Texts

    private func texts(_ messages: [ChatMessage], _ conversation: Conversation) -> some View {
        ScrollViewReader { scroll in
            ScrollView {
                VStack(spacing: 3) {
                    if model.hasMore {
                        Button("Show Earlier") {
                            let first = messages.first?.id
                            model.loadMore()
                            // Stay where the user was reading.
                            Task {
                                while model.openID == conversation.id, model.messages?.first?.id == first, model.hasMore { try? await Task.sleep(for: .milliseconds(20)) }
                                scroll.scrollTo(first, anchor: .top)
                            }
                        }
                        .controlSize(.small)
                        .padding(8)
                    }
                    let lastMine = messages.last { $0.sender == nil && !$0.content.isEvent }?.id
                    ForEach(Array(messages.enumerated()), id: \.element.id) { index, message in
                        let previous = index > 0 ? messages[index - 1] : nil
                        if isApart(message, previous) {
                            Text("\(MessageTimes.day(message.date)) \(MessageTimes.clock(message.date))")
                                .font(.caption).foregroundStyle(.secondary).padding(.top, 12).padding(.bottom, 4)
                        }
                        MessageRow(model: model, message: message, names: model.names,
                                   sender: conversation.isGroup && message.sender != nil && (previous?.sender != message.sender || previous?.content.isEvent == true || isApart(message, previous)),
                                   showsState: message.id == lastMine, openMessages: openMessages, context: context)
                    }
                    ForEach(model.openOutgoing) { OutgoingRow(outgoing: $0, dismiss: model.dismiss) }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
                .frame(maxWidth: .infinity)
                .background(ScrollFollower(restart: restart))
            }
        }
        .id(conversation.id)
    }

    /// Goes back to the end for another conversation and for each text sent from here.
    private var restart: Int {
        var hasher = Hasher()
        hasher.combine(model.openID)
        hasher.combine(model.openOutgoing.last?.id)
        return hasher.finalize()
    }

    private func isApart(_ message: ChatMessage, _ previous: ChatMessage?) -> Bool {
        previous.map { message.date.timeIntervalSince($0.date) > 3600 || !Calendar.current.isDate(message.date, inSameDayAs: $0.date) } ?? true
    }

    // MARK: Writing

    private func composer(_ conversation: Conversation) -> some View {
        HStack(alignment: .bottom, spacing: 8) {
            ChatInput(text: $model.draft, placeholder: "Message \(model.title(conversation))", submit: model.send) { input.view = $0 }
                .id(conversation.id)
                .padding(.horizontal, 10)
                .padding(.vertical, 7)
                .background(.background.opacity(0.5), in: .rect(cornerRadius: 10))
                .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(.separator))
            Button(action: model.send) { Image(systemName: "arrow.up.circle.fill").font(.system(size: 24)) }
                .buttonStyle(.borderless)
                .foregroundStyle(model.canSend ? AnyShapeStyle(.tint) : AnyShapeStyle(.tertiary))
                .disabled(!model.canSend)
                .help("Send")
                .accessibilityLabel("Send")
                .padding(.bottom, 3)
        }
        .padding(.horizontal, 16)
        .padding(.top, 8)
        .padding(.bottom, 14)
    }
}

private struct MessageRow: View {
    let model: MessagesModel
    let message: ChatMessage
    let names: ContactNames
    /// Whether the sender's name is above it.
    let sender: Bool
    let showsState: Bool
    let openMessages: () -> Void
    let context: PanelContext

    @State private var isHovered = false
    @State private var choosesReaction = false
    @FocusState private var isWriting: Bool

    private var isMine: Bool { message.sender == nil }

    var body: some View {
        if message.content.isEvent {
            Text(event).font(.caption).foregroundStyle(.secondary).padding(.vertical, 4)
        } else {
            VStack(alignment: isMine ? .trailing : .leading, spacing: 2) {
                if sender { Text(MessageTimes.firstName(message.sender, names)).font(.caption).foregroundStyle(.secondary).padding(.leading, 10).padding(.top, 4) }
                if let reply = message.reply {
                    Text("\(MessageTimes.firstName(reply.sender, names)): \(reply.text)").font(.caption).foregroundStyle(.secondary).lineLimit(1)
                        .padding(.horizontal, 8).overlay(alignment: .leading) { Capsule().fill(.tertiary).frame(width: 2) }.padding(.horizontal, 6)
                }
                ForEach(message.attachments) { AttachmentView(attachment: $0, openMessages: openMessages, context: context) }
                if model.editing == message.id { editor } else if !text.characters.isEmpty {
                    HStack(spacing: 4) {
                        if isMine { change }
                        Text(text)
                            .italic(message.content != .text)
                            .textSelection(.enabled)
                            .environment(\.openURL, OpenURLAction { open($0) })
                            .modifier(Bubble(isMine: isMine))
                        if !isMine { change }
                    }
                }
                if !message.reactions.isEmpty { reactions }
                if !note.isEmpty { Text(note).font(.caption2).foregroundStyle(message.state == .failed ? AnyShapeStyle(.red) : AnyShapeStyle(.secondary)).padding(.horizontal, 10) }
            }
            .padding(isMine ? .leading : .trailing, 34)
            .frame(maxWidth: .infinity, alignment: isMine ? .trailing : .leading)
            .contentShape(.rect)
            .onHover { isHovered = $0 }
            .help("\(MessageTimes.day(message.date)) \(MessageTimes.clock(message.date))")
            .accessibilityElement(children: .contain)
            .accessibilityLabel(MessageTimes.firstName(message.sender, names))
        }
    }

    // MARK: Reacting and editing

    /// Next to the text while the pointer is on it. It always has its place, so nothing moves.
    @ViewBuilder private var change: some View {
        let isChanging = model.changing == message.id
        ZStack {
            if isChanging { ProgressView().controlSize(.mini).accessibilityLabel("Messages is changing it") } else if model.canReact(to: message) {
                Button { choosesReaction = true } label: { Image(systemName: "face.smiling").font(.system(size: 13)).frame(width: 22, height: 22).contentShape(.rect) }
                    .buttonStyle(.plain)
                    .foregroundStyle(.secondary)
                    .opacity(isHovered || choosesReaction ? 1 : 0)
                    .disabled(model.changing != nil)
                    .help(model.canEdit(message) ? "React or edit" : "React")
                    .accessibilityLabel(model.canEdit(message) ? "React or edit" : "React")
                    .popover(isPresented: $choosesReaction, arrowEdge: .top) { choices }
            }
        }
        .frame(width: 22, height: 22)
    }

    private var choices: some View {
        let mine = message.myReaction
        // An emoji from Messages can be taken back here too.
        let kinds = MessageReaction.Kind.standard + (mine.map { $0.command != nil && !MessageReaction.Kind.standard.contains($0) ? [$0] : [] } ?? [])
        return HStack(spacing: 2) {
            ForEach(kinds, id: \.self) { kind in
                Button {
                    choosesReaction = false
                    model.react(kind, to: message.id)
                } label: {
                    Text(Self.symbol(kind)).font(.system(size: 18)).frame(width: 32, height: 32)
                        .background(kind == mine ? Color.accentColor.opacity(0.35) : .clear, in: .circle)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .help(kind == mine ? "Take it back" : kind.command ?? "")
                .accessibilityLabel(kind.command ?? "")
                .accessibilityAddTraits(kind == mine ? .isSelected : [])
            }
            if model.canEdit(message) {
                Divider().frame(height: 20).padding(.horizontal, 4)
                Button("Edit") {
                    choosesReaction = false
                    model.edit(message.id)
                }
                .buttonStyle(.borderless)
                .padding(.trailing, 6)
            }
        }
        .padding(8)
    }

    private var editor: some View {
        @Bindable var model = model
        let isSending = model.changing == message.id
        return VStack(alignment: .trailing, spacing: 6) {
            TextField("Message", text: $model.editedText, axis: .vertical)
                .textFieldStyle(.plain)
                .lineLimit(1...8)
                .focused($isWriting)
                .onSubmit(model.saveEdit)
                .onExitCommand { model.edit(nil) }
                .modifier(Bubble(isMine: true))
                .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(Color.accentColor))
            HStack(spacing: 8) {
                if isSending { ProgressView().controlSize(.mini) } else { Text("Messages comes to the front for a moment.").font(.caption2).foregroundStyle(.secondary) }
                Button("Cancel") { model.edit(nil) }
                Button("Save", action: model.saveEdit).buttonStyle(.borderedProminent)
            }
            .controlSize(.small)
        }
        .disabled(isSending)
        .frame(maxWidth: 420)
        .task { isWriting = true }
    }

    private var text: AttributedString {
        guard message.content == .text else { return AttributedString(message.summary) }
        var text = AttributedString(message.text)
        guard let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue) else { return text }
        for match in detector.matches(in: message.text, range: NSRange(message.text.startIndex..., in: message.text)) {
            guard let url = match.url, Self.isSafe(url), let range = Range(match.range, in: text) else { continue }
            text[range].link = url
            text[range].underlineStyle = .single
            text[range].foregroundColor = .primary
        }
        return text
    }

    /// Anyone can send a link. Those that would start something else on this Mac aren't offered.
    private static func isSafe(_ url: URL) -> Bool { ["http", "https", "mailto", "tel"].contains(url.scheme?.lowercased() ?? "") }

    private func open(_ url: URL) -> OpenURLAction.Result {
        guard Self.isSafe(url), !context.isDemo else { return .handled }
        NSWorkspace.shared.open(url)
        context.showTranslucent()
        return .handled
    }

    private var note: String {
        let state: String? = if !isMine { nil } else if message.state == .failed { "Not delivered" } else if !showsState { nil } else {
            switch message.state {
            case .sending: "Sending…"
            case .sent: "Sent"
            case .delivered: "Delivered"
            case .read: "Read"
            case .received, .failed: nil
            }
        }
        return [message.isEdited ? "Edited" : "", state ?? ""].filter { !$0.isEmpty }.joined(separator: " · ")
    }

    private var event: String {
        let who = MessageTimes.firstName(message.sender, names)
        return switch message.content {
        case .renamed(let name): name.map { "\(who) named the conversation “\($0)”" } ?? "\(who) removed the conversation’s name"
        case .added(let person): "\(who) added \(names.title(for: person))"
        case .removed(let person): "\(who) removed \(names.title(for: person))"
        case .left: "\(who) left the conversation"
        case .photoChanged: "\(who) changed the group photo"
        case .unsent: "\(who) unsent a message"
        case .text, .app, .unreadable: ""
        }
    }

    private var reactions: some View {
        HStack(spacing: 3) {
            ForEach(Array(message.reactions.enumerated()), id: \.offset) { _, reaction in
                Text(Self.symbol(reaction.kind)).font(.caption)
                    .padding(.horizontal, 5).padding(.vertical, 2)
                    .background(reaction.sender == nil ? AnyShapeStyle(Color.accentColor.opacity(0.3)) : AnyShapeStyle(.quaternary), in: .capsule)
                    .help(MessageTimes.firstName(reaction.sender, names))
                    .accessibilityLabel("\(MessageTimes.firstName(reaction.sender, names)) reacted with \(Self.symbol(reaction.kind))")
            }
        }
        .padding(.horizontal, 6)
    }

    private static func symbol(_ kind: MessageReaction.Kind) -> String {
        switch kind {
        case .love: "❤️"
        case .like: "👍"
        case .dislike: "👎"
        case .laugh: "😂"
        case .emphasize: "‼️"
        case .question: "❓"
        case .emoji(let emoji): emoji.isEmpty ? "🙂" : emoji
        case .sticker: "🏷️"
        }
    }
}

private struct Bubble: ViewModifier {
    let isMine: Bool

    func body(content: Content) -> some View {
        content.padding(.horizontal, 11).padding(.vertical, 7)
            .background(isMine ? AnyShapeStyle(Color.accentColor.opacity(0.3)) : AnyShapeStyle(.primary.opacity(0.1)), in: .rect(cornerRadius: 14))
    }
}

private struct OutgoingRow: View {
    let outgoing: MessagesModel.Outgoing
    let dismiss: (MessagesModel.Outgoing.ID) -> Void

    var body: some View {
        VStack(alignment: .trailing, spacing: 2) {
            Text(outgoing.text).modifier(Bubble(isMine: true)).opacity(0.6)
            if outgoing.isUnconfirmed {
                HStack(spacing: 6) {
                    Text("Maybe not sent. Look in Messages before you send it again.").foregroundStyle(.orange)
                    Button("OK") { dismiss(outgoing.id) }.controlSize(.mini)
                }
                .font(.caption2)
            } else {
                Text("Sending…").font(.caption2).foregroundStyle(.secondary).padding(.horizontal, 10)
            }
        }
        .padding(.leading, 60)
        .frame(maxWidth: .infinity, alignment: .trailing)
    }
}

private struct AttachmentView: View {
    let attachment: MessageAttachment
    let openMessages: () -> Void
    let context: PanelContext
    @State private var picture: CGImage?

    var body: some View {
        Button(action: open) {
            if let picture {
                Image(decorative: picture, scale: 2).resizable().scaledToFit()
                    .frame(maxWidth: min(CGFloat(picture.width) / 2, 260), maxHeight: min(CGFloat(picture.height) / 2, 260))
                    .clipShape(.rect(cornerRadius: 12))
            } else {
                HStack(spacing: 8) {
                    Image(systemName: symbol)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(attachment.name).lineLimit(1).truncationMode(.middle)
                        Text(attachment.isHere ? Int64(attachment.size).formatted(.byteCount(style: .file)) : "Not on this Mac. Open it in Messages")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
                .modifier(Bubble(isMine: false))
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(attachment.name)
        .task(id: attachment.path) {
            guard attachment.kind == .picture, attachment.isHere, let path = attachment.path else { return }
            picture = await Self.thumbnail(path)
        }
    }

    private var symbol: String {
        switch attachment.kind {
        case .picture: "photo"
        case .video: "video"
        case .audio: "waveform"
        case .file: "doc"
        }
    }

    /// Anyone can send a file. Only kinds that are just looked at or played are opened; the others are shown in Finder.
    private func open() {
        guard attachment.isHere, let path = attachment.path else { return openMessages() }
        let url = URL(filePath: path)
        if attachment.kind != .file || url.pathExtension.lowercased() == "pdf" { NSWorkspace.shared.open(url) } else { NSWorkspace.shared.activateFileViewerSelecting([url]) }
        context.showTranslucent()
    }

    private nonisolated static func thumbnail(_ path: String) async -> CGImage? {
        await Task.detached(priority: .userInitiated) {
            guard let source = CGImageSourceCreateWithURL(URL(filePath: path) as CFURL, nil) else { return nil }
            return CGImageSourceCreateThumbnailAtIndex(source, 0, [
                kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceThumbnailMaxPixelSize: 520,
            ] as CFDictionary)
        }.value
    }
}
