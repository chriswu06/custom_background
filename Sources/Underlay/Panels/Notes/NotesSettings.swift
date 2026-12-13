import SwiftUI
import UnderlayCore

/// The folders to look for coding notes in.
struct NotesSettings: View {
    let store: NotesStore

    var body: some View {
        Section {
            if store.projects.isEmpty {
                Text("No project folders yet.").foregroundStyle(.secondary)
            }
            ForEach(store.projects) { project in
                HStack(spacing: 8) {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(project.name)
                        Text((project.path as NSString).abbreviatingWithTildeInPath)
                            .font(.caption).foregroundStyle(.secondary).truncationMode(.middle)
                    }
                    .lineLimit(1)
                    .help(project.path)
                    Spacer(minLength: 0)
                    if project.isMissing {
                        Image(systemName: "questionmark.folder").foregroundStyle(.orange).accessibilityHidden(true)
                        Text("Missing").foregroundStyle(.secondary)
                            .help("This folder isn't there right now. Its notes show again when it is back.")
                    }
                    Button { store.removeProject(project.path) } label: { Image(systemName: "minus.circle") }
                        .buttonStyle(.borderless)
                        .help("Remove from this list")
                        .accessibilityLabel("Remove \(project.name)")
                }
            }
            Button("Add Folder…", action: addFolder)
            if let problem = store.projectProblem { NoteProblemText(problem) }
        } header: {
            Text("Project folders")
        } footer: {
            SettingsNote("Coding notes are kept in each project, in a file named .underlay-notes.json. Removing a folder from this list keeps that file.")
                .multilineTextAlignment(.leading)
        }
    }

    private func addFolder() {
        if let path = NotesOpenPanel.chooseProject() { store.addProject(path) }
    }
}
