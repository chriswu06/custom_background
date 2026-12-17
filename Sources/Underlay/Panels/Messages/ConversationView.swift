import AppKit
import ImageIO
import QuickLookThumbnailing
import SwiftUI
import UnderlayCore

/// The open conversation and the field to answer in.
struct ConversationView: View {
    @Bindable var model: MessagesModel
    let input: MessagesPanel.InputHolder
    let context: PanelContext
    let openMessages: () -> Void
    @State private var isDropping = false

    var body: some View {
        if let conversation = model.open {
            VStack(spacing: 0) {
                HStack(spacing: 6) {
                    Text(model.title(conversation)).font(.headline).lineLimit(1)
                        .help(conversation.people.map(model.names.title).joined(separator: "\n"))
                    if model.canMute { AlertsButton(model: model, conversation: conversation) }
                }
                .padding(.vertical, 6)
                if let problem = model.changeProblem { ErrorBannerView(message: problem.advice, dismiss: model.dismissProblem) }
                if let problem = model.problem { ErrorBannerView(message: problem.advice, dismiss: model.dismissProblem) }
                if let problem = model.fileProblem { ErrorBannerView(message: problem, dismiss: model.dismissProblem) }
                if let messages = model.messages { texts(messages, conversation) } else { Spacer() }
                if !model.draftFiles.isEmpty { files }
                if let target = model.replyTarget { replyBar(target) }
                composer(conversation)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .overlay {
                if isDropping {
                    RoundedRectangle(cornerRadius: 12).fill(Color.accentColor.opacity(0.12))
                        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Color.accentColor, style: StrokeStyle(lineWidth: 2, dash: [8, 5])))
                        .overlay(Label("Attach to your message", systemImage: "paperclip").font(.headline).padding(12).background(.regularMaterial, in: .capsule))
                        .padding(8).allowsHitTesting(false)
                }
            }
            .onDrop(of: [.fileURL, .image, .movie], isTargeted: $isDropping) { providers in
                PastedFiles.load(providers) { attach($0) }
                return true
            }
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
                                .font(.meta).foregroundStyle(.secondary).padding(.top, 12).padding(.bottom, 4)
                        }
                        MessageRow(model: model, message: message, names: model.names,
                                   sender: conversation.isGroup && message.sender != nil && (previous?.sender != message.sender || previous?.content.isEvent == true || isApart(message, previous)),
                                   showsState: message.id == lastMine, openMessages: openMessages, context: context, reply: reply)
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

    /// The answer is written in the usual field.
    private func reply(_ id: ChatMessage.ID) {
        model.reply(to: id)
        if let field = input.view { field.window?.makeFirstResponder(field) }
    }

    private func attach(_ files: [URL]) {
        // A reply is only text.
        guard model.replyingTo == nil else { return }
        model.attach(files)
        // The text to go with it.
        if let field = input.view { field.window?.makeFirstResponder(field) }
    }

    /// What goes out with the next text.
    private var files: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 8) {
                ForEach(model.draftFiles, id: \.self) { file in
                    HStack(spacing: 6) {
                        FilePicture(file: file, size: 36)
                        Text(file.lastPathComponent).font(.callout).lineLimit(1).truncationMode(.middle).frame(maxWidth: 150)
                        Button { model.detach(file) } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary) }
                            .buttonStyle(.plain).help("Don’t send it").accessibilityLabel("Remove \(file.lastPathComponent)")
                    }
                    .padding(6)
                    .glassCard(10)
                }
            }
            .padding(.horizontal, 16)
        }
        .scrollIndicators(.never)
        .fixedSize(horizontal: false, vertical: true)
        .padding(.top, 6)
    }

    /// What the text being written answers, above the field.
    private func replyBar(_ target: ChatMessage) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "arrowshape.turn.up.left").foregroundStyle(.secondary).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                Text(target.sender == nil ? "Reply to your text" : "Reply to \(MessageTimes.firstName(target.sender, model.names))").font(.meta).foregroundStyle(.secondary)
                Text(target.summary).font(.callout).lineLimit(1).truncationMode(.tail)
            }
            Spacer(minLength: 0)
            if !model.draftFiles.isEmpty { Text("Files go with your next text").font(.meta).foregroundStyle(.secondary) }
            Button { model.reply(to: nil) } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary) }
                .buttonStyle(.plain)
                .help("Write a text of its own instead")
                .accessibilityLabel("Don’t reply")
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .overlay(alignment: .leading) { Capsule().fill(Color.accentColor).frame(width: 3).padding(.vertical, 6) }
        .glassCard(10)
        .padding(.horizontal, 16)
        .padding(.top, 6)
        .accessibilityElement(children: .combine)
    }

    private func composer(_ conversation: Conversation) -> some View {
        let isReplying = model.replyingTo != nil
        return HStack(alignment: .bottom, spacing: 8) {
            Button { FilePanels.chooseFiles(for: input.view?.window, several: true, folders: false) { if let files = $0 { attach(files) } } } label: {
                Image(systemName: "paperclip").font(.system(size: 16)).frame(width: 26, height: 30).contentShape(.rect)
            }
            .buttonStyle(.borderless)
            .disabled(isReplying)
            .help(isReplying ? "A reply is only text" : "Attach pictures or files. You can also drop them here or paste them")
            .accessibilityLabel("Attach pictures or files")
            ChatInput(text: $model.draft, placeholder: isReplying ? "Reply" : "Message \(model.title(conversation))",
                      submit: model.send, attach: attach) { input.view = $0 }
                .id(conversation.id)
                .padding(.horizontal, 10)
                .padding(.vertical, 7)
                .glassCard(12, isRaised: false)
            Button(action: model.send) { Image(systemName: "arrow.up.circle.fill").font(.system(size: 24)) }
                .buttonStyle(.borderless)
                .foregroundStyle(model.canSend ? AnyShapeStyle(.tint) : AnyShapeStyle(.tertiary))
                .disabled(!model.canSend)
                .help(isReplying ? "Send the reply. Messages comes to the front for a moment." : "Send")
                .accessibilityLabel(isReplying ? "Send Reply" : "Send")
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
    let reply: (ChatMessage.ID) -> Void

    @State private var isHovered = false
    @State private var choosesReaction = false
    /// Every emoji, instead of the row of reactions.
    @State private var showsAllEmoji = false
    @AppStorage(RecentEmoji.key) private var recentList = ""
    @FocusState private var isWriting: Bool

    private var isMine: Bool { message.sender == nil }

    var body: some View {
        if message.content.isEvent {
            Text(event).font(.meta).foregroundStyle(.secondary).padding(.vertical, 4)
        } else {
            VStack(alignment: isMine ? .trailing : .leading, spacing: 2) {
                if sender { Text(MessageTimes.firstName(message.sender, names)).font(.meta).foregroundStyle(.secondary).padding(.leading, 10).padding(.top, 4) }
                if let reply = message.reply {
                    Text("\(MessageTimes.firstName(reply.sender, names)): \(reply.text)").font(.meta).foregroundStyle(.secondary).lineLimit(1)
                        .padding(.horizontal, 8).overlay(alignment: .leading) { Capsule().fill(.tertiary).frame(width: 2) }.padding(.horizontal, 6)
                }
                ForEach(message.attachments) { AttachmentView(attachment: $0, isMine: isMine, openMessages: openMessages, context: context) }
                if model.editing == message.id { editor } else if !text.characters.isEmpty {
                    HStack(spacing: 4) {
                        if isMine { change }
                        Text(text)
                            .italic(message.content != .text)
                            .textSelection(.enabled)
                            .environment(\.openURL, OpenURLAction { open($0) })
                            .overlay(RightClicks())
                            .modifier(Bubble(isMine: isMine))
                        if !isMine { change }
                    }
                    .contextMenu { menu }
                }
                if !message.reactions.isEmpty { reactions }
                if !note.isEmpty { Text(note).font(.meta).foregroundStyle(message.state == .failed ? AnyShapeStyle(.red) : AnyShapeStyle(.secondary)).padding(.horizontal, 10) }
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

    /// Next to the text, faint until the pointer is on it. Not hidden, because nobody would look for it.
    @ViewBuilder private var change: some View {
        let isChanging = model.changing == message.id
        ZStack {
            if isChanging { ProgressView().controlSize(.mini).accessibilityLabel("Messages is changing it") } else if model.canReact(to: message) {
                Button { choosesReaction = true } label: { Image(systemName: "face.smiling").font(.system(size: 13)).frame(width: 22, height: 22).contentShape(.rect) }
                    .buttonStyle(.plain)
                    .foregroundStyle(.secondary)
                    .opacity(isHovered || choosesReaction ? 1 : 0.45)
                    .disabled(model.changing != nil)
                    .help(model.canEdit(message) ? "React, reply or edit" : "React or reply")
                    .accessibilityLabel(model.canEdit(message) ? "React, reply or edit" : "React or reply")
                    .popover(isPresented: $choosesReaction, arrowEdge: .top) { choices }
                    .onChange(of: choosesReaction) { if !choosesReaction { showsAllEmoji = false } }
            }
        }
        .frame(width: 22, height: 22)
    }

    @ViewBuilder private var menu: some View {
        if model.canReact(to: message) {
            ForEach(MessageReaction.Kind.standard, id: \.self) { kind in
                Button("\(Self.symbol(kind))  \(kind == message.myReaction ? "Take Back" : kind.command ?? "")") { model.react(kind, to: message.id) }
            }
            .disabled(model.changing != nil)
            if case .emoji(let emoji)? = message.myReaction {
                Button("\(emoji)  Take Back") { model.react(.emoji(emoji), to: message.id) }.disabled(model.changing != nil)
            }
            Button("Other Emoji…") {
                showsAllEmoji = true
                choosesReaction = true
            }
            .disabled(model.changing != nil)
        } else {
            Text(message.isIMessage ? "Can’t react to this message" : "Reactions work only in iMessage")
        }
        Divider()
        if model.canReply(to: message) {
            Button("Reply") { reply(message.id) }
            Divider()
        }
        if isMine, message.isIMessage {
            Button(model.canEdit(message) ? "Edit" : "Edit (only for 15 minutes after sending)") { model.edit(message.id) }
                .disabled(!model.canEdit(message) || model.changing != nil)
        }
        Button("Copy") {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(message.text, forType: .string)
        }
        .disabled(message.text.isEmpty)
    }

    @ViewBuilder private var choices: some View {
        if showsAllEmoji {
            EmojiPicker(chosen: { if case .emoji(let emoji)? = message.myReaction { emoji } else { nil } }()) { emoji in
                choosesReaction = false
                RecentEmoji.add(emoji)
                model.react(.emoji(emoji), to: message.id)
            }
            .padding(8)
        } else {
            reactionRow
        }
    }

    private var reactionRow: some View {
        let mine = message.myReaction
        // An emoji from Messages can be taken back here too, and those used lately are at hand.
        let mineExtra = mine.map { $0.command != nil && !MessageReaction.Kind.standard.contains($0) ? [$0] : [] } ?? []
        let recent = RecentEmoji.list(recentList).prefix(4).map { MessageReaction.Kind.emoji($0) }.filter { kind in !mineExtra.contains(kind) }
        let kinds = MessageReaction.Kind.standard + mineExtra + recent
        return HStack(spacing: 2) {
            ForEach(kinds, id: \.self) { kind in
                Button {
                    choosesReaction = false
                    if case .emoji(let emoji) = kind { RecentEmoji.add(emoji) }
                    model.react(kind, to: message.id)
                } label: {
                    Text(Self.symbol(kind)).font(.system(size: 18)).frame(width: 32, height: 32)
                        .background(kind == mine ? Color.accentColor.opacity(0.35) : .clear, in: .circle)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .help(kind == mine ? "Take it back" : Self.name(kind))
                .accessibilityLabel(Self.name(kind))
                .accessibilityAddTraits(kind == mine ? .isSelected : [])
            }
            Button { showsAllEmoji = true } label: {
                Image(systemName: "plus").font(.system(size: 14, weight: .medium)).frame(width: 32, height: 32).background(.quaternary, in: .circle).contentShape(.rect)
            }
            .buttonStyle(.plain)
            .help("Any other emoji")
            .accessibilityLabel("Other emoji")
            Divider().frame(height: 20).padding(.horizontal, 4)
            Button("Reply") {
                choosesReaction = false
                reply(message.id)
            }
            .buttonStyle(.borderless)
            .padding(.trailing, model.canEdit(message) ? 0 : 6)
            if model.canEdit(message) {
                Button("Edit") {
                    choosesReaction = false
                    model.edit(message.id)
                }
                .buttonStyle(.borderless)
                .padding(.leading, 6)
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
                if isSending { ProgressView().controlSize(.mini) } else { Text("Messages comes to the front for a moment.").font(.meta).foregroundStyle(.secondary) }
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
            guard let url = match.url, url.isSafeLink, let range = Range(match.range, in: text) else { continue }
            text[range].link = url
            text[range].underlineStyle = .single
            text[range].foregroundColor = .primary
        }
        return text
    }

    private func open(_ url: URL) -> OpenURLAction.Result {
        guard url.isSafeLink, !context.isDemo else { return .handled }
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
                Text(Self.symbol(reaction.kind)).font(.meta)
                    .padding(.horizontal, 5).padding(.vertical, 2)
                    .background(reaction.sender == nil ? AnyShapeStyle(Color.accentColor.opacity(0.3)) : AnyShapeStyle(.quaternary), in: .capsule)
                    .help(MessageTimes.firstName(reaction.sender, names))
                    .accessibilityLabel("\(MessageTimes.firstName(reaction.sender, names)) reacted with \(Self.symbol(reaction.kind))")
            }
        }
        .padding(.horizontal, 6)
    }

    /// What it is called, such as "Heart" or "melting face".
    private static func name(_ kind: MessageReaction.Kind) -> String {
        if case .emoji(let emoji) = kind { return EmojiCatalog.find(emoji)?.name ?? emoji }
        return kind.command ?? ""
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
            if let reply = outgoing.reply {
                Text(reply.text).font(.meta).foregroundStyle(.secondary).lineLimit(1)
                    .padding(.horizontal, 8).overlay(alignment: .leading) { Capsule().fill(.tertiary).frame(width: 2) }.padding(.horizontal, 6)
            }
            Group {
                if outgoing.file != nil { Label(outgoing.text, systemImage: "paperclip").lineLimit(1).truncationMode(.middle) } else { Text(outgoing.text) }
            }
            .modifier(Bubble(isMine: true)).opacity(0.6)
            if outgoing.isUnconfirmed {
                HStack(spacing: 6) {
                    Text("Maybe not sent. Look in Messages before you send it again.").foregroundStyle(.orange)
                    Button("OK") { dismiss(outgoing.id) }.controlSize(.mini)
                }
                .font(.meta)
            } else {
                Text("Sending…").font(.meta).foregroundStyle(.secondary).padding(.horizontal, 10)
            }
        }
        .padding(.leading, 60)
        .frame(maxWidth: .infinity, alignment: .trailing)
    }
}

private struct AttachmentView: View {
    let attachment: MessageAttachment
    let isMine: Bool
    let openMessages: () -> Void
    let context: PanelContext
    @State private var picture: CGImage?

    var body: some View {
        Button(action: open) {
            if let picture {
                Image(decorative: picture, scale: 2).resizable().scaledToFit()
                    .frame(maxWidth: min(CGFloat(picture.width) / 2, 260), maxHeight: min(CGFloat(picture.height) / 2, 260))
                    .clipShape(.rect(cornerRadius: 12))
                    .overlay {
                        if attachment.kind == .video { Image(systemName: "play.circle.fill").font(.system(size: 38)).foregroundStyle(.white, .black.opacity(0.45)) }
                    }
            } else {
                HStack(spacing: 8) {
                    if attachment.isHere, attachment.kind == .file, let path = attachment.path { FilePicture(file: URL(filePath: path), size: 36) } else { Image(systemName: symbol) }
                    VStack(alignment: .leading, spacing: 1) {
                        Text(attachment.name).lineLimit(1).truncationMode(.middle)
                        Text(attachment.isHere ? Int64(attachment.size).formatted(.byteCount(style: .file)) : "Not on this Mac. Open it in Messages")
                            .font(.meta).foregroundStyle(.secondary)
                    }
                }
                .modifier(Bubble(isMine: isMine))
            }
        }
        .buttonStyle(.plain)
        .help(attachment.name)
        .accessibilityLabel(attachment.name)
        .task(id: attachment.path) {
            guard attachment.isHere, let path = attachment.path else { return }
            switch attachment.kind {
            case .picture: picture = await Self.thumbnail(path)
            case .video: picture = await FilePicture.picture(of: URL(filePath: path), size: 260)
            case .audio, .file: break
            }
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

/// What Finder would show for a file: its first page or picture, or else its icon.
private struct FilePicture: View {
    let file: URL
    let size: CGFloat
    @State private var picture: CGImage?

    var body: some View {
        Group {
            if let picture { Image(decorative: picture, scale: 2).resizable().scaledToFit() } else { Image(nsImage: NSWorkspace.shared.icon(forFile: file.path)).resizable().scaledToFit() }
        }
        .frame(width: size, height: size)
        .clipShape(.rect(cornerRadius: 5))
        .accessibilityHidden(true)
        .task(id: file) { picture = await Self.picture(of: file, size: size) }
    }

    static func picture(of file: URL, size: CGFloat) async -> CGImage? {
        let request = QLThumbnailGenerator.Request(fileAt: file, size: CGSize(width: size, height: size), scale: 2, representationTypes: .thumbnail)
        return try? await QLThumbnailGenerator.shared.generateBestRepresentation(for: request).cgImage
    }
}

/// Hides or shows the conversation's alerts in Messages, and so on the user's other devices too.
private struct AlertsButton: View {
    let model: MessagesModel
    let conversation: Conversation

    var body: some View {
        if model.muting == conversation.id {
            ProgressView().controlSize(.small).accessibilityLabel(conversation.isMuted ? "Showing alerts" : "Hiding alerts")
        } else {
            Button { model.setAlerts(hidden: !conversation.isMuted, for: conversation.id) } label: {
                Image(systemName: conversation.isMuted ? "bell.slash.fill" : "bell").font(.callout.weight(.semibold))
                    .foregroundStyle(conversation.isMuted ? Color.orange : .secondary)
                    .frame(width: 22, height: 22).contentShape(.rect)
            }
            .buttonStyle(.plain)
            .disabled(model.muting != nil || model.changing != nil)
            .help(conversation.isMuted ? "Alerts are hidden in Messages. Click to show them again." : "Hide alerts for this conversation in Messages, on all your devices")
            .accessibilityLabel(conversation.isMuted ? "Show Alerts" : "Hide Alerts")
        }
    }
}

/// The same in the menu of a conversation in the list.
struct AlertsMenuItem: View {
    let model: MessagesModel
    let conversation: Conversation

    var body: some View {
        if model.canMute {
            Button(conversation.isMuted ? "Show Alerts" : "Hide Alerts", systemImage: conversation.isMuted ? "bell" : "bell.slash") {
                model.setAlerts(hidden: !conversation.isMuted, for: conversation.id)
            }
            .disabled(model.muting != nil || model.changing != nil)
        }
    }
}
