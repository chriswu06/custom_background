import SwiftUI
import UniformTypeIdentifiers
import UnderlayCore

struct FilesView: View {
    let model: FilesModel
    let context: PanelContext
    let searchField: AppSearchField
    @State private var isTarget = false

    var body: some View {
        VStack(spacing: 0) {
            PanelHeader(title: "Files", overlay: context.overlay) {
                AppSearchFieldView(field: searchField, query: model.query).frame(minWidth: 80, idealWidth: 200, maxWidth: 200)
                Button(action: choose) { Image(systemName: "pin") }
                    .help("Pin files or folders…")
                    .accessibilityLabel("Pin files or folders")
            }
            if let problem = model.problem { ErrorBannerView(message: problem, dismiss: model.dismissProblem) }
            content.frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .overlay {
            if isTarget {
                RoundedRectangle(cornerRadius: 10).strokeBorder(Color.accentColor, lineWidth: 2)
                    .overlay { Label("Pin", systemImage: "pin.fill").padding(12).background(.regularMaterial, in: .capsule) }
                    .padding(8).allowsHitTesting(false)
            }
        }
        .dropDestination(for: URL.self) { urls, _ in
            let files = urls.filter(\.isFileURL)
            model.pin(files)
            return !files.isEmpty
        } isTargeted: { isTarget = $0 }
    }

    private func choose() {
        guard !context.isDemo else { return }
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = true
        panel.prompt = "Pin"
        panel.message = "Pinned files and folders are always at the top of Files."
        panel.level = .modalPanel
        NSApp.activate()
        if panel.runModal() == .OK { model.pin(panel.urls) }
    }

    @ViewBuilder private var content: some View {
        if !model.shown.isEmpty {
            list
        } else if model.isSearching || !model.hasLoaded {
            ProgressView().controlSize(.small)
        } else if model.hasQuery {
            if model.query.filter({ !$0.isWhitespace }).count < 2 {
                ContentUnavailableView("Keep Typing", systemImage: "magnifyingglass", description: Text("Files are found by their names, from two letters on."))
            } else {
                ContentUnavailableView("No file name matches “\(model.query)”", systemImage: "magnifyingglass",
                                       description: Text("This looks in your home folder and iCloud Drive."))
            }
        } else {
            ContentUnavailableView("No Recent Files", systemImage: "folder",
                                   description: Text("Files you opened in the last 30 days are listed here, as far as Spotlight knows them. Drop a file or folder here to pin it."))
        }
    }

    private var list: some View {
        ScrollViewReader { scroll in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 1) {
                    if model.hasQuery {
                        rows(model.shown)
                    } else {
                        if !model.pinned.isEmpty {
                            title("Pinned")
                            rows(model.pinned)
                        }
                        if !model.recents.isEmpty {
                            title("Recent")
                            rows(model.recents)
                        }
                    }
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 8)
                .inColumn()
            }
            .onChange(of: model.selection) { _, id in
                if let id { scroll.scrollTo(id) }
            }
        }
    }

    private func title(_ text: String) -> some View {
        Text(text).font(.callout.weight(.semibold)).foregroundStyle(.secondary).padding(.horizontal, 8).padding(.top, 8).padding(.bottom, 3)
            .accessibilityAddTraits(.isHeader)
    }

    private func rows(_ items: [FileItem]) -> some View {
        ForEach(items) { FileRow(item: $0, model: model, context: context) }
    }
}

private struct FileRow: View {
    let item: FileItem
    let model: FilesModel
    let context: PanelContext
    @State private var isHovered = false

    var body: some View {
        let isSelected = model.selection == item.id, isMissing = model.isMissing(item), isPinned = model.isPinned(item)
        Button { run(.open) } label: {
            HStack(spacing: 10) {
                Image(nsImage: FileIcons.icon(for: item)).resizable().scaledToFit().frame(width: 28, height: 28)
                VStack(alignment: .leading, spacing: 1) {
                    Text(item.name).lineLimit(1).truncationMode(.middle)
                    Text(isMissing ? "Not there now · \(folder)" : folder).font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                }
                Spacer(minLength: 8)
                if let date = item.lastUsed, !isPinned { Text(Self.time(date)).font(.caption).foregroundStyle(.secondary).monospacedDigit() }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .opacity(isMissing ? 0.5 : 1)
            .background(RoundedRectangle(cornerRadius: 7).fill(isSelected ? AnyShapeStyle(Color.accentColor.opacity(0.3)) : AnyShapeStyle(.primary.opacity(isHovered ? 0.06 : 0))))
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .onDrag { NSItemProvider(object: item.url as NSURL) }
        .help(item.path)
        .contextMenu {
            Button("Open") { run(.open) }
            Button("Show in Finder") { run(.reveal) }
            if item.isFolder, context.overlay.panels.contains(.vscode) { Button("Open in VS Code") { context.showCode(item.path) } }
            Divider()
            if isPinned { Button("Unpin") { model.unpin(item) } } else { Button("Pin") { model.pin([item.url]) } }
            Button("Copy Path") {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(item.path, forType: .string)
            }
        }
        .accessibilityLabel("\(item.name), \(folder)\(isMissing ? ", not there now" : "")")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private var folder: String { item.folder(home: model.home) }

    private func run(_ action: FileAction) { Task { await model.perform(action, item) } }

    private static func time(_ date: Date) -> String {
        let geometry = AppSettings().geometry
        if geometry.calendar.isDateInToday(date) { return date.formatted(geometry.dateStyle.hour().minute()) }
        if geometry.calendar.isDateInYesterday(date) { return "Yesterday" }
        return date.formatted(geometry.dateStyle.month().day())
    }
}

/// By type rather than from the file, so that macOS has no reason to ask about the folder it is in.
@MainActor
private enum FileIcons {
    private static var icons: [String: NSImage] = [:]

    static func icon(for item: FileItem) -> NSImage {
        let ending = item.url.pathExtension, key = item.type ?? "." + ending
        if let icon = icons[key] { return icon }
        let icon = NSWorkspace.shared.icon(for: item.type.flatMap { UTType($0) } ?? UTType(filenameExtension: ending) ?? .data)
        icons[key] = icon
        return icon
    }
}
