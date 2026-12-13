import SwiftUI
import UnderlayCore

/// The look shared by notes and the ones being written.
struct NoteCardBackground: ViewModifier {
    func body(content: Content) -> some View {
        content
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.quaternary.opacity(0.5), in: .rect(cornerRadius: 8))
    }
}

struct NoteProblemText: View {
    let text: String

    init(_ text: String) { self.text = text }

    var body: some View {
        Label {
            Text(text).fixedSize(horizontal: false, vertical: true)
        } icon: {
            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
        }
        .font(.callout)
    }
}

private struct NoteIconButton: View {
    let title: String
    let symbol: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol).frame(width: 24, height: 20).contentShape(.rect)
        }
        .buttonStyle(.borderless)
        .help(title)
        .accessibilityLabel(title)
    }
}

struct NoteCard: View {
    let item: NoteItem
    let store: NotesStore
    let showTranslucent: () -> Void

    /// Longer notes are shown in full while editing.
    private static let maxLines = 12

    private var isCoding: Bool { item.source != .general }
    private var edit: NoteEdit? { store.edits[item.id] }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let edit {
                if isCoding { place }
                editor(edit)
            } else {
                HStack(alignment: .top, spacing: 12) {
                    content
                    if store.canChange(item) { buttons }
                }
            }
            if let problem { NoteProblemText(problem) }
        }
        .modifier(NoteCardBackground())
    }

    // MARK: Reading

    private var content: some View {
        Button { if isCoding { open() } else { startEditing() } } label: {
            VStack(alignment: .leading, spacing: 6) {
                if isCoding { place }
                Text(item.note.text.isEmpty ? "Empty note" : item.note.text)
                    .foregroundStyle(item.note.text.isEmpty ? .secondary : .primary)
                    .lineLimit(Self.maxLines)
                    .multilineTextAlignment(.leading)
                Text(date).font(.caption).foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .help(isCoding ? "Open in VS Code" : "Edit")
        .accessibilityHint(isCoding ? "Opens the file in VS Code" : "Edits the note")
    }

    /// The project, the file with the line, and what the line says.
    private var place: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Text(item.project ?? "")
                    .font(.caption.weight(.medium))
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(.quaternary, in: .capsule)
                    .layoutPriority(1)
                if let file = item.note.place?.file, item.spot != .ignored {
                    Text(verbatim: "\(file):\(line)").font(.callout.monospaced()).foregroundStyle(.secondary)
                        .truncationMode(.middle)
                }
            }
            .lineLimit(1)
            if let lineText, !lineText.isEmpty {
                // Cut here: a line of packed code can be megabytes long.
                Text(verbatim: String(lineText.prefix(300))).font(.callout.monospaced()).lineLimit(1)
                    .accessibilityLabel("Line: \(String(lineText.prefix(300)))")
            }
        }
    }

    private var line: Int {
        if case .found(_, let line, _) = item.spot { line } else { item.note.place?.line ?? 1 }
    }

    private var lineText: String? {
        switch item.spot {
        case .found(_, _, let text): text
        case .missing: item.note.place?.lineText
        case .none, .ignored: nil
        }
    }

    private var problem: String? {
        if let problem = edit?.problem { return "Not saved yet. " + problem }
        if let problem = store.openProblem(item.id) { return problem }
        return switch item.spot {
        case .missing: "This file isn't there. It may have been moved or deleted."
        case .ignored: "This note points outside its project, so it can't be opened."
        case .found, .none: nil
        }
    }

    private var date: String {
        let style = AppSettings().geometry.dateStyle.month(.abbreviated).day().hour().minute()
        let isThisYear = Calendar.current.isDate(item.note.updated, equalTo: Date(), toGranularity: .year)
        return item.note.updated.formatted(isThisYear ? style : style.year())
    }

    private var buttons: some View {
        HStack(spacing: 4) {
            if isCoding { NoteIconButton(title: "Edit", symbol: "pencil", action: startEditing) }
            deleteButton
        }
    }

    private var deleteButton: some View {
        NoteIconButton(title: "Delete", symbol: "trash") { store.delete(item.id) }
    }

    private func open() {
        if store.open(item) { showTranslucent() }
    }

    private func startEditing() { store.startEditing(item.id) }

    // MARK: Editing

    private func editor(_ edit: NoteEdit) -> some View {
        let key = item.id
        return VStack(alignment: .leading, spacing: 8) {
            NoteTextEditor(text: edit.text, label: "Note", onChange: { store.setText($0, of: key) },
                           onSubmit: { store.finishEditing(key) }, onEnd: { store.finishEditing(key) })
                .id(edit.id)
                .background(.background.opacity(0.5), in: .rect(cornerRadius: 6))
            switch store.conflict(key) {
            case .changed:
                NoteProblemText("Another tool changed this note. Its version stays, and your text will be saved as a separate note.")
            case .deleted:
                NoteProblemText("Another tool deleted this note. Your text will be saved as a new note.")
            case nil: EmptyView()
            }
            HStack(spacing: 10) {
                deleteButton
                Spacer()
                if edit.problem != nil { Button("Discard Changes") { store.discardEdit(key) } }
                Button(edit.problem == nil ? "Done" : "Try Again") { store.finishEditing(key) }.help("Save (⌘↩)")
            }
        }
    }
}
