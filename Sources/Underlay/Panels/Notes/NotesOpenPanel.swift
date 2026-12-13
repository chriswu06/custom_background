import AppKit

/// Call these from an event handler, not from a `Task`: a modal window stalls the main queue there.
@MainActor
enum NotesOpenPanel {
    static func chooseFile(startingIn folder: String?) -> String? {
        let panel = NSOpenPanel()
        panel.message = "Choose the file the note is about."
        if let folder { panel.directoryURL = URL(filePath: folder, directoryHint: .isDirectory) }
        return run(panel)
    }

    static func chooseProject() -> String? {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.message = "Choose a project folder."
        panel.prompt = "Add"
        return run(panel)
    }

    private static func run(_ panel: NSOpenPanel) -> String? {
        panel.level = .modalPanel
        NSApp.activate()
        return panel.runModal() == .OK ? panel.url?.path(percentEncoded: false) : nil
    }
}
