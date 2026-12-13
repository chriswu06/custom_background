import AppKit

/// The questions for files and folders, as sheets. Nil means Cancel.
@MainActor
enum VSCodeFilePanels {
    static func chooseFolder(for window: NSWindow?, button: String, completion: @escaping (String?) -> Void) {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.prompt = button
        panel.message = "Choose a folder for VS Code."
        show(panel, over: window) { completion($0 ? panel.url?.path : nil) }
    }

    static func chooseFiles(for window: NSWindow?, several: Bool, folders: Bool, completion: @escaping ([URL]?) -> Void) {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = several
        panel.canChooseDirectories = folders
        show(panel, over: window) { completion($0 ? panel.urls : nil) }
    }

    static func chooseDestination(for window: NSWindow?, name: String, completion: @escaping (URL?) -> Void) {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = name
        show(panel, over: window) { completion($0 ? panel.url : nil) }
    }

    private static func show(_ panel: NSSavePanel, over window: NSWindow?, completion: @escaping (Bool) -> Void) {
        guard let window else { return completion(false) }
        panel.beginSheetModal(for: window) { completion($0 == .OK) }
    }
}
