import SwiftUI
import UnderlayCore

/// A general note that is being written for the first time.
struct NewNoteCard: View {
    let store: NotesStore

    var body: some View {
        if let new = store.newNote {
            VStack(alignment: .leading, spacing: 8) {
                NoteTextEditor(text: new.text, label: "New note", onChange: { store.newNote?.text = $0 },
                               onSubmit: store.finishNewNote, onEnd: store.finishNewNote)
                    .id(new.id)
                    .background(.background.opacity(0.5), in: .rect(cornerRadius: 6))
                if let problem = new.problem { NoteProblemText("Not saved yet. " + problem) }
                HStack(spacing: 10) {
                    Spacer()
                    Button("Discard", action: store.discardNewNote)
                    Button(new.problem == nil ? "Done" : "Try Again", action: store.finishNewNote).help("Save (⌘↩)")
                }
            }
            .modifier(NoteCardBackground())
        }
    }
}

/// A coding note that is being written: its file, its line, and its text.
struct NewCodingNoteCard: View {
    let store: NotesStore
    @FocusState private var isTypingLine: Bool

    var body: some View {
        if let new = store.newCodingNote {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 10) {
                    Button(new.path == nil ? "Choose File…" : "Change File…", action: chooseFile)
                    if let path = new.path {
                        Text(verbatim: new.file ?? (path as NSString).lastPathComponent)
                            .font(.callout.monospaced()).lineLimit(1).truncationMode(.middle)
                            .help(path)
                    }
                    Spacer(minLength: 0)
                    TextField("Line", text: Binding(get: { new.line }, set: store.setLine), prompt: Text("Line"))
                        .labelsHidden()
                        .focused($isTypingLine)
                        .textFieldStyle(.roundedBorder)
                        .multilineTextAlignment(.trailing)
                        .frame(width: 70)
                        .accessibilityLabel("Line number")
                        .layoutPriority(1)
                }
                if new.path != nil { check(new) }
                NoteTextEditor(text: new.text, label: "Note", takesFocus: false,
                               onChange: { store.newCodingNote?.text = $0 }, onSubmit: store.finishNewCodingNote)
                    .id(new.id)
                    .background(.background.opacity(0.5), in: .rect(cornerRadius: 6))
                if let problem = new.problem { NoteProblemText(problem) }
                HStack(spacing: 10) {
                    Spacer()
                    Button("Discard", action: store.discardNewCodingNote)
                    Button("Add Note", action: store.finishNewCodingNote).disabled(!new.isComplete).help("Add (⌘↩)")
                }
            }
            .modifier(NoteCardBackground())
        }
    }

    /// The project and the line's text, so that a wrong file or number is noticed.
    @ViewBuilder private func check(_ new: NewCodingNote) -> some View {
        if let folder = new.suggestedProject {
            let name = (folder as NSString).lastPathComponent
            HStack(spacing: 10) {
                Text("This file isn't in one of your project folders.").foregroundStyle(.secondary)
                Button(action: store.addSuggestedProject) { Text(verbatim: "Add Project “\(name)”") }
                    .help(Text(verbatim: "Add \(folder) as a project folder"))
            }
            .font(.callout)
        } else if let project = new.project {
            Text(verbatim: "Project: \((project as NSString).lastPathComponent)").font(.callout).foregroundStyle(.secondary).help(project)
        }
        if let problem = new.lineProblem {
            NoteProblemText(problem)
        } else if new.hidesLine {
            NoteHiddenLineText("This line may hold a password or key, so its text isn't shown or saved.")
        } else if let text = new.lineText {
            Text(verbatim: text.isEmpty ? "This line is empty." : String(text.prefix(300)))
                .font(text.isEmpty ? .callout : .callout.monospaced())
                .foregroundStyle(text.isEmpty ? .secondary : .primary)
                .lineLimit(1)
        }
    }

    private func chooseFile() {
        guard let path = NotesOpenPanel.chooseFile(startingIn: store.fileFolder) else { return }
        store.chooseFile(path)
        isTypingLine = true
    }
}
