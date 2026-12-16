import AppKit
import SwiftUI
import UnderlayCore

struct MessagesView: View {
    @Bindable var model: MessagesModel
    let contacts: ContactsBook
    let input: MessagesPanel.InputHolder
    let context: PanelContext
    @FocusState private var isSearching: Bool

    var body: some View {
        VStack(spacing: 0) {
            PanelHeader(title: "Messages", overlay: context.overlay) {
                Button { openMessages() } label: { Image(systemName: "arrow.up.forward.app") }
                    .help("Open the Messages app, for a new conversation, and to mark texts as read")
                    .accessibilityLabel("Open the Messages app")
            }
            switch model.status {
            case .loading: ProgressView().controlSize(.small).frame(maxWidth: .infinity, maxHeight: .infinity).accessibilityLabel("Reading your messages")
            case .unavailable(let error): unavailable(error)
            case .ready:
                HStack(spacing: 0) {
                    list.frame(width: 250)
                    Divider()
                    ConversationView(model: model, input: input, context: context, openMessages: openMessages)
                }
            }
        }
        .onChange(of: contacts.names, initial: true) { model.names = contacts.names }
    }

    private func openMessages() {
        guard !context.isDemo else { return }
        Task { try? await MessagesApp.open() }
        context.showTranslucent()
    }

    private func unavailable(_ error: AppleDatabaseError) -> some View {
        ContentUnavailableView {
            Label(error == .notPermitted ? "Messages Needs Full Disk Access" : "Your Messages Can’t Be Shown", systemImage: error == .notPermitted ? "lock" : "message")
        } description: {
            Text(error == .notPermitted
                ? "macOS keeps your messages in a place that apps can only read with Full Disk Access. Underlay only reads them there: it changes nothing, keeps no copy and sends them nowhere.\n\nTurn Underlay on in System Settings → Privacy & Security → Full Disk Access. macOS may ask you to reopen Underlay."
                : error.advice)
        } actions: {
            if error == .notPermitted {
                Button("Open System Settings…") {
                    NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles")!)
                    context.showTranslucent()
                }
                .buttonStyle(.borderedProminent)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: Conversations

    /// Opens it with the cursor in the message field, which is made anew for each conversation.
    private func open(_ id: Conversation.ID) {
        let previous = input.view, isSame = id == model.openID
        model.open(id)
        Task {
            for _ in 0..<25 {
                if let field = input.view, let window = field.window, isSame || field !== previous {
                    window.makeFirstResponder(field)
                    return
                }
                try? await Task.sleep(for: .milliseconds(20))
            }
        }
    }

    private var list: some View {
        VStack(spacing: 6) {
            TextField("Search names", text: $model.search)
                .focused($isSearching)
                .onChange(of: input.searches) { isSearching = true }
                .textFieldStyle(.roundedBorder)
                .padding(.horizontal, 12)
                .padding(.top, 4)
            if contacts.access == .notDetermined {
                Button("Show Names from Contacts…") { contacts.ask() }.controlSize(.small)
            }
            ScrollViewReader { scroll in
                ScrollView {
                    if !model.pinned.isEmpty {
                        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4, alignment: .top), count: 3), spacing: 4) {
                            ForEach(model.pinned) { conversation in
                                PinnedConversation(model: model, conversation: conversation, isOpen: conversation.id == model.openID) { open(conversation.id) }
                            }
                        }
                        .padding(.horizontal, 8)
                        .padding(.bottom, 6)
                    }
                    LazyVStack(spacing: 2) {
                        ForEach(model.unpinned) { conversation in
                            ConversationRow(model: model, conversation: conversation, isOpen: conversation.id == model.openID) { open(conversation.id) }
                        }
                    }
                    .padding(.horizontal, 8)
                    .padding(.bottom, 8)
                }
                .onChange(of: model.openID) { if let id = model.openID { scroll.scrollTo(id) } }
            }
            .overlay {
                if model.shown.isEmpty { Text(model.search.isEmpty ? "No messages" : "Nobody found").foregroundStyle(.secondary) }
            }
        }
    }
}

/// One that is pinned in Messages, as a circle like there.
private struct PinnedConversation: View {
    let model: MessagesModel
    let conversation: Conversation
    let isOpen: Bool
    let open: () -> Void

    var body: some View {
        let unread = model.unread(conversation), title = model.title(conversation)
        Button(action: open) {
            VStack(spacing: 4) {
                Circle().fill(Color.accentColor.opacity(0.28)).frame(width: 46, height: 46)
                    .overlay {
                        if let initials { Text(initials).font(.system(size: 15, weight: .semibold)) } else {
                            Image(systemName: conversation.isGroup ? "person.2.fill" : "person.fill").font(.system(size: 17))
                        }
                    }
                    .overlay(alignment: .topLeading) {
                        if unread > 0 { Circle().fill(Color.accentColor).frame(width: 12, height: 12).overlay(Circle().strokeBorder(.white, lineWidth: 1.5)) }
                    }
                    .overlay(alignment: .bottomTrailing) {
                        if conversation.isMuted { Image(systemName: "bell.slash.fill").font(.system(size: 9)).padding(3).background(.regularMaterial, in: .circle) }
                    }
                // Two lines, the same for every pin, so that a name such as "Boat Weekend" isn't cut in a narrow list.
                Text(title).font(.meta).fontWeight(unread > 0 ? .semibold : .regular).lineLimit(2, reservesSpace: true).multilineTextAlignment(.center)
            }
            .padding(.vertical, 7)
            .padding(.horizontal, 2)
            .frame(maxWidth: .infinity)
            .background(RoundedRectangle(cornerRadius: 10).fill(isOpen ? Color.accentColor.opacity(0.22) : .clear))
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .help(conversation.last.map { "\(title)\n\($0.text)" } ?? title)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityValue(["pinned", unread > 0 ? "\(unread) unread" : "", conversation.isMuted ? "muted" : ""].filter { !$0.isEmpty }.joined(separator: ", "))
        .accessibilityAddTraits(isOpen ? [.isButton, .isSelected] : .isButton)
        .contextMenu { AlertsMenuItem(model: model, conversation: conversation) }
        .id(conversation.id)
    }

    private var initials: String? {
        guard !conversation.isGroup, let person = conversation.people.first, let name = model.names.name(for: person) else { return nil }
        let letters = name.split(separator: " ").compactMap(\.first)
        return letters.isEmpty ? nil : String(letters.count > 1 ? [letters[0], letters.last!] : [letters[0]]).uppercased()
    }
}

private struct ConversationRow: View {
    let model: MessagesModel
    let conversation: Conversation
    let isOpen: Bool
    let open: () -> Void

    var body: some View {
        let unread = model.unread(conversation), title = model.title(conversation)
        Button(action: open) { 
            HStack(alignment: .top, spacing: 8) {
                Circle().fill(unread > 0 ? Color.accentColor : .clear).frame(width: 8, height: 8).padding(.top, 5)
                VStack(alignment: .leading, spacing: 1) {
                    HStack(spacing: 4) {
                        Text(title).fontWeight(unread > 0 ? .semibold : .medium).lineLimit(1)
                        if conversation.isMuted { Image(systemName: "bell.slash.fill").font(.meta).foregroundStyle(.secondary).accessibilityLabel("Muted") }
                        Spacer(minLength: 4)
                        if let last = conversation.last { Text(MessageTimes.short(last.date)).font(.meta).foregroundStyle(.secondary) }
                    }
                    Text(summary).font(.callout).foregroundStyle(.secondary).lineLimit(2).multilineTextAlignment(.leading)
                }
            }
            .padding(.vertical, 6)
            .padding(.trailing, 8)
            .padding(.leading, 4)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 8).fill(isOpen ? Color.accentColor.opacity(0.22) : .clear))
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityValue([unread > 0 ? "\(unread) unread" : "", conversation.isMuted ? "muted" : "", summary].filter { !$0.isEmpty }.joined(separator: ", "))
        .accessibilityAddTraits(isOpen ? [.isButton, .isSelected] : .isButton)
        .contextMenu { AlertsMenuItem(model: model, conversation: conversation) }
        .id(conversation.id)
    }

    private var summary: String {
        guard let last = conversation.last else { return "" }
        let who = last.sender == nil ? "You: " : conversation.isGroup ? MessageTimes.firstName(last.sender, model.names) + ": " : ""
        return who + last.text
    }
}

/// How the panel writes times and names.
@MainActor
enum MessageTimes {
    static func clock(_ date: Date) -> String { date.formatted(AppSettings().geometry.dateStyle.hour().minute()) }

    static func day(_ date: Date) -> String {
        let calendar = Calendar.current
        if calendar.isDateInToday(date) { return "Today" }
        if calendar.isDateInYesterday(date) { return "Yesterday" }
        let isRecent = date > calendar.date(byAdding: .day, value: -6, to: calendar.startOfDay(for: .now))!
        let format = Date.FormatStyle(locale: Locale(identifier: "en_US"))
        if isRecent { return date.formatted(format.weekday(.wide)) }
        let isThisYear = calendar.isDate(date, equalTo: .now, toGranularity: .year)
        return date.formatted(isThisYear ? format.weekday(.abbreviated).month(.abbreviated).day() : format.month(.abbreviated).day().year())
    }

    static func short(_ date: Date) -> String { Calendar.current.isDateInToday(date) ? clock(date) : day(date) }

    static func firstName(_ address: String?, _ names: ContactNames) -> String {
        guard let address else { return "You" }
        guard let name = names.name(for: address) else { return names.title(for: address) }
        return name.split(separator: " ").first.map(String.init) ?? name
    }
}
