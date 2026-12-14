import SwiftUI
import UnderlayCore

struct NotesView: View {
    @Bindable var store: NotesStore
    @Bindable var state: NotesViewState
    let overlay: OverlayState
    let showTranslucent: () -> Void

    @FocusState private var isSearching: Bool

    /// Lines of text get hard to read beyond this.
    private static let columnWidth: CGFloat = 820

    private var hasMessages: Bool { store.notice != nil || !store.issues(state.list).isEmpty }
    private var canAdd: Bool { state.list == .coding || store.canAddGeneralNote }

    var body: some View {
        VStack(spacing: 0) {
            header
            // On the desktop it can't be used, but says why some notes are missing.
            if overlay.isInteractive || !store.search.isEmpty {
                searchField
                    .frame(maxWidth: Self.columnWidth)
                    .padding(.horizontal, 16)
                    .padding(.bottom, 8)
            }
            ForEach(store.issues(state.list)) { issue in
                NotesMessageBar(symbol: "exclamationmark.triangle.fill", text: issue.message)
                    .help(issue.path)
            }
            if let notice = store.notice {
                NotesMessageBar(symbol: "info.circle.fill", text: notice, dismiss: store.dismissNotice)
            }
            list
            if let deleted = store.deleted {
                Divider().opacity(0.4)
                undoBar(deleted)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .onChange(of: state.searchRequests) { isSearching = true }
        .onChange(of: state.list) { store.finishAll() }
    }

    private var header: some View {
        PanelHeader(title: "Notes", overlay: overlay) {
            Picker("List", selection: $state.list) {
                ForEach(NotesList.allCases) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .fixedSize()
            Button { state.startNewNote(in: store) } label: { Image(systemName: "plus") }
                .keyboardShortcut("n") // the panel only hears of it while nothing is typed in
                .disabled(!canAdd || overlay.panel != .notes || !overlay.isInteractive)
                .help(state.list == .general ? "New note (⌘N)" : "New coding note (⌘N)")
                .accessibilityLabel(state.list == .general ? "New note" : "New coding note")
                .padding(.horizontal, 8)
        }
    }

    private var searchField: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
            TextField("Search", text: $store.search, prompt: Text(state.list == .general ? "Search notes" : "Search notes, files and projects"))
                .textFieldStyle(.plain)
                .focused($isSearching)
            if !store.search.isEmpty {
                Button { store.search = "" } label: { Image(systemName: "xmark.circle.fill") }
                    .buttonStyle(.plain)
                    .foregroundStyle(.secondary)
                    .help("Clear search")
                    .accessibilityLabel("Clear search")
            }
        }
        .padding(.horizontal, 8)
        .frame(height: 28)
        .background(.quaternary.opacity(0.5), in: .rect(cornerRadius: 7))
    }

    private var list: some View {
        let items = store.items(state.list)
        let completed = store.items(state.list, completed: true)
        let hasNew = state.list == .general ? store.newNote != nil : store.newCodingNote != nil
        return GeometryReader { area in
            ScrollViewReader { scroll in
                ScrollView {
                    LazyVStack(spacing: 8) {
                        if state.list == .general {
                            if store.newNote != nil { NewNoteCard(store: store).id("new") }
                        } else if store.newCodingNote != nil {
                            NewCodingNoteCard(store: store).id("new")
                        }
                        ForEach(items, id: \.row) { item in
                            NoteCard(item: item, store: store, showTranslucent: showTranslucent)
                        }
                        if items.isEmpty, completed.isEmpty, !hasNew, store.isLoaded { emptyText.padding(.top, 48) }
                        if !completed.isEmpty { completedGroup(completed, hasOpen: !items.isEmpty || hasNew) }
                    }
                    .frame(maxWidth: Self.columnWidth)
                    .padding(.horizontal, 16)
                    .padding(.top, hasMessages ? 8 : 0)
                    .padding(.bottom, 16)
                    .frame(maxWidth: .infinity, minHeight: area.size.height, alignment: .top)
                    // A click beside the notes ends typing.
                    .contentShape(.rect)
                    .onTapGesture { state.endTyping() }
                }
                .onChange(of: hasNew) { if hasNew { scroll.scrollTo("new", anchor: .top) } }
            }
        }
    }

    private var query: String { store.search.trimmingCharacters(in: .whitespaces) }

    /// Out of the way, unless something is searched for or one of its notes is being edited.
    @ViewBuilder private func completedGroup(_ items: [NoteItem], hasOpen: Bool) -> some View {
        let isSearch = !query.isEmpty
        let isExpanded = state.showsCompleted || isSearch || items.contains { store.edits[$0.id] != nil }
        if !hasOpen, !isSearch {
            Text("No open notes.").foregroundStyle(.secondary).frame(maxWidth: .infinity).padding(.vertical, 24)
        }
        Button {
            state.endTyping()
            state.showsCompleted = !isExpanded
        } label: {
            HStack(spacing: 6) {
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .rotationEffect(.degrees(isExpanded ? 90 : 0))
                    .frame(width: 12)
                Text("Completed").fontWeight(.medium)
                Text(verbatim: "\(items.count)").monospacedDigit()
                Spacer(minLength: 0)
            }
            .font(.callout)
            .foregroundStyle(.secondary)
            .padding(.horizontal, 12)
            .frame(height: 28)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .disabled(isSearch) // what is found is always shown
        .help(isExpanded ? "Hide completed notes" : "Show completed notes")
        .accessibilityLabel("Completed notes, \(items.count)")
        .accessibilityValue(isExpanded ? "Expanded" : "Collapsed")
        if isExpanded {
            ForEach(items, id: \.row) { item in
                NoteCard(item: item, store: store, showTranslucent: showTranslucent)
            }
        }
    }

    private var emptyText: some View {
        let text = if !query.isEmpty, store.hasNotes(state.list) {
            "No notes match “\(query)”."
        } else if state.list == .general {
            store.canAddGeneralNote ? "No general notes yet. Press ⌘N to write one." : ""
        } else {
            "No coding notes yet. Press ⌘N to write one about a line of code.\nNotes in your project folders show up here once the folders are added in Settings → Panels."
        }
        return Text(text).foregroundStyle(.secondary).multilineTextAlignment(.center).frame(maxWidth: .infinity)
    }

    private func undoBar(_ text: String) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "trash").foregroundStyle(.secondary)
            Text(verbatim: "Deleted “\(text.split(separator: "\n").first.map(String.init) ?? "Empty note")”").lineLimit(1)
            Spacer(minLength: 8)
            Button("Undo") { store.undoDelete() }
            Button { store.dismissDeleted() } label: { Image(systemName: "xmark") }
                .buttonStyle(.borderless)
                .help("Dismiss")
                .accessibilityLabel("Dismiss")
        }
        .font(.callout)
        .padding(.horizontal, 16)
        .frame(height: 36)
    }
}

private struct NoteRow: Hashable {
    let key: NoteKey
    let isCompleted: Bool
}

private extension NoteItem {
    /// Another one once the note changes groups: the lazy stack would show the old card there, as it was.
    var row: NoteRow { NoteRow(key: id, isCompleted: note.completed != nil) }
}

/// Something to know about, across the panel's width.
private struct NotesMessageBar: View {
    let symbol: String
    let text: String
    var dismiss: (() -> Void)?

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: symbol).foregroundStyle(.yellow)
            Text(text).font(.callout).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 8)
            if let dismiss {
                Button(action: dismiss) { Image(systemName: "xmark") }
                    .buttonStyle(.borderless)
                    .help("Dismiss")
                    .accessibilityLabel("Dismiss")
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 6)
        .background(.yellow.opacity(0.12))
    }
}
