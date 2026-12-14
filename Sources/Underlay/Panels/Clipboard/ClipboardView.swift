import AppKit
import SwiftUI
import UnderlayCore

struct ClipboardView: View {
    let history: ClipboardHistory
    let context: PanelContext
    @State private var isCopied = false

    var body: some View {
        VStack(spacing: 0) {
            PanelHeader(title: "Clipboard", overlay: context.overlay) { controls }
            if let problem = history.problem { ErrorBannerView(message: problem, dismiss: history.dismissProblem) }
            notice
            content.frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .overlay(alignment: .bottom) {
            if isCopied {
                Text("Copied").padding(.horizontal, 14).padding(.vertical, 8).background(.regularMaterial, in: .capsule).padding(.bottom, 24)
            }
        }
        .task(id: history.copies) {
            guard history.copies > 0 else { return }
            isCopied = true
            try? await Task.sleep(for: .seconds(1.2))
            if !Task.isCancelled { isCopied = false }
        }
    }

    /// Asks first. From a click, not from a `Task`.
    static func clearAll(_ history: ClipboardHistory) {
        if Prompts.clearClipboardHistory(count: history.items.count) { history.clearAll() }
    }

    @ViewBuilder private var controls: some View {
        if history.status != .notStarted {
            Button { history.isPaused.toggle() } label: { Image(systemName: history.isPaused ? "play.fill" : "pause.fill") }
                .help(history.isPaused ? "Record again" : "Pause: what you copy isn’t recorded")
                .accessibilityLabel(history.isPaused ? "Record again" : "Pause recording")
        }
        if !history.items.isEmpty {
            Button { Self.clearAll(history) } label: { Image(systemName: "trash") }
                .help("Clear All…")
                .accessibilityLabel("Clear all")
        }
    }

    // MARK: What is going on

    @ViewBuilder private var notice: some View {
        switch history.status {
        case .paused:
            bar("pause.circle", "Paused. What you copy now is never added.") { Button("Record Again") { history.isPaused = false } }
        case .needsAccess(let access) where !history.items.isEmpty:
            bar("lock", accessText(access)) { accessButton(access) }
        case .notStarted where !history.items.isEmpty:
            bar("info.circle", "Nothing is being recorded.") { Button("Start") { history.start() } }
        default:
            switch history.leftOut {
            case .marked: bar("eye.slash", "The last thing you copied is marked as private or temporary, so it isn’t kept.") { EmptyView() }
            case .tooLarge: bar("arrow.up.left.and.arrow.down.right", "The last thing you copied has over 10 MB, so it isn’t kept.") { EmptyView() }
            case nil: EmptyView()
            }
        }
    }

    private func bar(_ symbol: String, _ text: String, @ViewBuilder button: () -> some View) -> some View {
        HStack(spacing: 8) {
            Image(systemName: symbol).foregroundStyle(.secondary)
            Text(text).font(.callout).lineLimit(3)
            Spacer(minLength: 8)
            button().controlSize(.small)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 5)
        .background(.primary.opacity(0.06))
    }

    private func accessText(_ access: ClipboardAccess) -> String {
        access == .notAsked
            ? "macOS hasn’t asked about the clipboard yet, maybe because it was empty. Copy some text, then try again."
            : "Nothing is being recorded. In System Settings → Privacy & Security → Paste from Other Apps, set Underlay to Allow. Otherwise macOS would ask about everything you copy."
    }

    @ViewBuilder private func accessButton(_ access: ClipboardAccess) -> some View {
        if access == .notAsked {
            Button("Try Again") { history.askAgain() }
        } else {
            Button("Open System Settings…") {
                SharedClipboard.openSystemSettings()
                context.showTranslucent()
            }
        }
    }

    @ViewBuilder private var content: some View {
        if !history.items.isEmpty {
            ClipboardList(history: history)
        } else if !history.isLoaded {
            ProgressView().controlSize(.small).accessibilityLabel("Reading the history")
        } else {
            switch history.status {
            case .notStarted:
                ContentUnavailableView {
                    Label("Keep What You Copy", systemImage: "doc.on.clipboard")
                } description: {
                    Text("After you press Start, everything copied on this Mac is listed here, to copy again or delete. It stays on this Mac.\n\nWhat password managers mark as private is never read. But a password copied from an app that doesn’t mark it looks like any other text, and is kept. Pause, delete single items or clear all whenever you like.")
                } actions: {
                    Button("Start") { history.start() }.buttonStyle(.borderedProminent)
                }
            case .needsAccess(let access):
                ContentUnavailableView {
                    Label("Underlay Can’t Read the Clipboard", systemImage: "lock")
                } description: {
                    Text(accessText(access))
                } actions: {
                    accessButton(access)
                }
            case .recording:
                ContentUnavailableView("Nothing Copied Yet", systemImage: "doc.on.clipboard", description: Text("What you copy from now on is listed here."))
            case .paused:
                ContentUnavailableView("No Items", systemImage: "doc.on.clipboard")
            }
        }
    }
}

private struct ClipboardList: View {
    let history: ClipboardHistory

    var body: some View {
        let geometry = AppSettings().geometry
        ScrollViewReader { scroll in
            ScrollView {
                LazyVStack(spacing: 2) {
                    ForEach(history.items) { item in
                        ClipboardRow(history: history, item: item, isSelected: history.selection.contains(item.id), time: time(item.date, geometry))
                    }
                }
                .padding(.horizontal, 8)
                .padding(.bottom, 8)
                .inColumn()
            }
            .onChange(of: history.focused) { _, id in
                if let id { scroll.scrollTo(id) }
            }
        }
    }

    private func time(_ date: Date, _ geometry: WeekGeometry) -> String {
        let style = geometry.calendar.isDateInToday(date) ? geometry.dateStyle : geometry.dateStyle.month().day()
        return date.formatted(style.hour().minute())
    }
}

private struct ClipboardRow: View {
    let history: ClipboardHistory
    let item: ClipboardItem
    let isSelected: Bool
    let time: String
    @State private var isHovered = false

    var body: some View {
        HStack(alignment: .center, spacing: 10) {
            ClipboardPreview(item: item, disk: history.disk).frame(width: 52, height: 40)
            VStack(alignment: .leading, spacing: 3) {
                text.frame(maxWidth: .infinity, alignment: .leading)
                details.font(.caption).foregroundStyle(.secondary)
            }
            HStack(spacing: 8) {
                Button { copy() } label: { Image(systemName: "doc.on.doc") }.help("Copy again").accessibilityLabel("Copy again")
                Button { delete() } label: { Image(systemName: "trash") }.help("Delete").accessibilityLabel("Delete")
            }
            .buttonStyle(.borderless)
            .opacity(isHovered ? 1 : 0)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .background(RoundedRectangle(cornerRadius: 7).fill(isSelected ? AnyShapeStyle(Color.accentColor.opacity(0.3)) : AnyShapeStyle(.primary.opacity(isHovered ? 0.06 : 0))))
        .contentShape(.rect)
        .onHover { isHovered = $0 }
        // Both at once, so that the first click selects without waiting for a second one.
        .simultaneousGesture(TapGesture(count: 2).onEnded { copy() })
        .simultaneousGesture(TapGesture().onEnded {
            let keys = NSEvent.modifierFlags
            history.click(item.id, extending: keys.contains(.shift), toggling: keys.contains(.command))
        })
        .contextMenu {
            Button("Copy Again") { copy() }
            Button("Delete") { delete() }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spoken)
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
        .accessibilityAction { history.click(item.id) }
        .accessibilityAction(named: "Copy again") { copy() }
        .accessibilityAction(named: "Delete") { delete() }
    }

    private func copy() { Task { await history.copy([item.id]) } }

    private func delete() {
        history.click(item.id)
        history.deleteSelection()
    }

    // MARK: Texts

    @ViewBuilder private var text: some View {
        switch item.kind {
        case .text: Text(shown).lineLimit(3)
        case .link: Text(shown).lineLimit(2).truncationMode(.middle)
        case .picture: Text("Picture")
        case .files: Text(names).lineLimit(2)
        case .other: Text("Something from \(item.source?.name ?? "an app") that only some apps can paste")
        }
    }

    /// Without the empty lines and spaces it may begin with.
    private var shown: String {
        let text = item.text.trimmingCharacters(in: .whitespacesAndNewlines)
        return item.length > item.text.count ? text + "…" : text
    }

    private var names: String {
        let names = item.paths.prefix(5).map { ($0 as NSString).lastPathComponent }.joined(separator: ", ")
        return item.paths.count > 5 ? "\(names) and \(item.paths.count - 5) more" : names
    }

    private var missing: Int { item.paths.count { !FileManager.default.fileExists(atPath: $0) } }

    private var details: some View {
        HStack(spacing: 5) {
            Text(time).monospacedDigit()
            if let source = item.source { Text("· \(source.name)") }
            if item.kind == .text, item.length > item.text.count { Text("· \(item.length.formatted()) characters") }
            if item.kind == .picture { Text("· \(item.size.formatted(.byteCount(style: .file)))") }
            if item.kind == .files, missing > 0 {
                Text(missing == item.paths.count ? "· no longer there" : "· \(missing) no longer there").foregroundStyle(.orange)
            }
        }
        .lineLimit(1)
    }

    private var spoken: String {
        let what = switch item.kind {
        case .text: String(shown.prefix(200))
        case .link: "Link, \(shown)"
        case .picture: "Picture"
        case .files: "Files, \(names)"
        case .other: "Other content"
        }
        return [what, time, item.source?.name].compactMap(\.self).joined(separator: ", ")
    }
}

/// A small picture, the file's icon, or a symbol.
private struct ClipboardPreview: View {
    let item: ClipboardItem
    let disk: ClipboardDisk
    @State private var picture: CGImage?

    var body: some View {
        switch item.kind {
        case .picture:
            Group {
                if let picture {
                    Image(picture, scale: 2, label: Text("Picture")).resizable().scaledToFit().clipShape(.rect(cornerRadius: 4))
                } else {
                    symbol("photo")
                }
            }
            .task(id: item.id) { picture = await disk.thumbnail(item.id, pixels: 160) }
        case .files where item.paths.contains(where: FileManager.default.fileExists):
            Image(nsImage: NSWorkspace.shared.icon(forFile: item.paths.first(where: FileManager.default.fileExists) ?? "")).resizable().scaledToFit().frame(height: 32)
        case .files: symbol("questionmark.folder")
        case .link: symbol("link")
        case .text: symbol("text.alignleft")
        case .other: symbol("square.on.circle")
        }
    }

    private func symbol(_ name: String) -> some View { Image(systemName: name).font(.title3).foregroundStyle(.secondary) }
}
