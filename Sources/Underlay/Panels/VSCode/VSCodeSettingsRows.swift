import SwiftUI
import UnderlayCore

/// Settings → Panels → VS Code.
struct VSCodeSettingsRows: View {
    let model: VSCodeModel
    @State private var asksToForget = false
    @State private var window: NSWindow?

    var body: some View {
        Group {
            Section {
                LabeledContent("Folder at the start") {
                    VStack(alignment: .trailing, spacing: 6) {
                        Text(model.chosenFolder.map { URL(filePath: $0).lastPathComponent } ?? "The one open last")
                            .lineLimit(1).truncationMode(.middle)
                            .help(model.chosenFolder ?? "")
                        HStack {
                            if model.chosenFolder != nil {
                                Button("Use Last") { model.useFolderAtStart(nil) }
                            }
                            Button("Choose…") { model.chooseFolderAtStart(for: window) }
                        }
                    }
                }
            } footer: {
                SettingsNote("VS Code opens it the next time it starts in Underlay.").multilineTextAlignment(.leading)
            }
            Section {
                Button("Forget Agreement and Data…", role: .destructive) { asksToForget = true }
                    .disabled(model.isForgetting)
            } footer: {
                SettingsNote("Ends VS Code in Underlay and deletes its server part, with the extensions, settings and sign-ins you have there. Your files and the VS Code app stay as they are.").multilineTextAlignment(.leading)
            }
        }
        .disabled(model.isDemo)
        .background(WindowFinder { window = $0 })
        .alert("Forget the agreement and data of VS Code in Underlay?", isPresented: $asksToForget) {
            Button("Forget", role: .destructive) { model.forget() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Its extensions, settings and sign-ins are deleted, and so are changes to files you have not saved there.")
        }
    }
}

/// The window a view is in, for a sheet.
private struct WindowFinder: NSViewRepresentable {
    final class FinderView: NSView {
        var found: (NSWindow?) -> Void = { _ in }
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            DispatchQueue.main.async { [weak self] in self?.found(self?.window) }
        }
    }

    let found: (NSWindow?) -> Void

    func makeNSView(context: Context) -> FinderView {
        let view = FinderView()
        view.found = found
        return view
    }

    func updateNSView(_ view: FinderView, context: Context) {}
}
