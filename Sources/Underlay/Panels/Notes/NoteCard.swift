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

/// Instead of a line that `SecretLines` keeps out of sight.
struct NoteHiddenLineText: View {
    let text: String

    init(_ text: String) { self.text = text }

    var body: some View {
        Label {
            Text(text).fixedSize(horizontal: false, vertical: true)
        } icon: {
            Image(systemName: "eye.slash")
        }
        .font(.callout)
        .foregroundStyle(.secondary)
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

    private var isCoding: Bool { item.isCoding }
    private var isCompleted: Bool { item.note.completed != nil }
    private var edit: NoteEdit? { store.edits[item.id] }

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            if store.canChange(item) { completeButton }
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
        }
        .modifier(NoteCardBackground())
    }

    // MARK: Reading

    private var content: some View {
        Button { if isCoding { open() } else { startEditing() } } label: {
            VStack(alignment: .leading, spacing: 6) {
                if isCoding { place }
                Text(verbatim: item.note.text.isEmpty ? "Empty note" : item.note.text)
                    .strikethrough(isCompleted)
                    .foregroundStyle(item.note.text.isEmpty ? .secondary : .primary)
                    .lineLimit(Self.maxLines)
                    .multilineTextAlignment(.leading)
                if !details.isEmpty { Text(verbatim: details).font(.caption).foregroundStyle(.secondary) }
            }
            .opacity(isCompleted ? 0.6 : 1)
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
                Text(verbatim: item.project ?? "")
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
            if item.hidesLine {
                NoteHiddenLineText("This line may hold a password or key, so it isn't shown.")
            } else if let lineText, !lineText.isEmpty {
                // Cut here: a line of packed code can be megabytes long.
                Text(verbatim: String(lineText.prefix(300))).font(.callout.monospaced()).lineLimit(1)
                    .accessibilityLabel(Text(verbatim: "Line: " + lineText.prefix(300)))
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
        case .ignored: "This note doesn't name a file in its project, so it can't be opened."
        case .found, .none: nil
        }
    }

    /// The time, unless the file has no valid one, and the project of a general note that is stored in one.
    private var details: String {
        let time = switch item.note.completed {
        case .at(let date): "Completed " + Self.string(date)
        case .unknown: "Completed"
        case nil: item.note.updated.map(Self.string) ?? ""
        }
        return [time, isCoding ? "" : item.project ?? ""].filter { !$0.isEmpty }.joined(separator: " · ")
    }

    private static func string(_ date: Date) -> String {
        let style = AppSettings().geometry.dateStyle.month(.abbreviated).day().hour().minute()
        let isThisYear = Calendar.current.isDate(date, equalTo: Date(), toGranularity: .year)
        return date.formatted(isThisYear ? style : style.year())
    }

    private var completeButton: some View {
        NoteIconButton(title: isCompleted ? "Reopen" : "Complete", symbol: isCompleted ? "checkmark.circle.fill" : "circle") {
            store.setCompleted(!isCompleted, item.id)
        }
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
