import SwiftUI
import UnderlayCore

struct TaskEditorView: View {
    @State var draft: TaskDraft
    /// Nil when creating.
    let original: GoogleTask?
    let store: TaskStore
    /// Called as soon as there is something to lose by closing the editor.
    let onEdited: () -> Void
    let close: () -> Void

    @FocusState private var isTitleFocused: Bool
    @State private var error: String?

    var body: some View {
        VStack(spacing: 0) {
            Form {
                Section {
                    TextField("Title", text: $draft.title, prompt: Text("Add title")).focused($isTitleFocused)
                    DatePicker("Date", selection: $draft.day, displayedComponents: .date)
                    Picker("List", selection: $draft.listID) {
                        ForEach(store.lists) { Text($0.title ?? "Tasks").tag($0.id) }
                    }
                    LabeledContent("Notes") {
                        TextEditor(text: $draft.notes)
                            .font(.body)
                            .scrollContentBackground(.hidden)
                            .padding(4)
                            .frame(height: 110)
                            .background(.quaternary.opacity(0.5), in: .rect(cornerRadius: 6))
                    }
                } footer: {
                    Text("Google gives other apps a task's date but not its time. A time set in Google Calendar can only be seen and changed there.")
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .multilineTextAlignment(.leading)
                }
            }
            .formStyle(.grouped)
            Divider()
            HStack {
                if let error { Text(error).foregroundStyle(.red).font(.callout) }
                Spacer()
                Button("Cancel", action: close).keyboardShortcut(.cancelAction)
                Button("Save", action: save).keyboardShortcut("s").buttonStyle(.borderedProminent)
            }
            .padding(12)
        }
        .frame(width: 460, height: 400)
        .onChange(of: draft) { onEdited() }
        .task { isTitleFocused = true } // in onAppear the field isn't in the window yet
    }

    private func save() {
        error = draft.validationError()
        guard error == nil else { return }
        let (draft, original, store) = (draft, original, store)
        Task {
            if let original { await store.update(original, with: draft) } else { await store.create(draft) }
        }
        close()
    }
}
