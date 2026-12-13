import SwiftUI
import UnderlayCore

struct SpotifySearchView: View {
    let model: SpotifyModel
    let artwork: ArtworkStore
    let isRoomy: Bool

    var body: some View {
        @Bindable var search = model.search
        VStack(spacing: 0) {
            VStack(spacing: 5) {
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass").foregroundStyle(.secondary).accessibilityHidden(true)
                    SearchField(model: model).frame(height: 18)
                    if model.search.isSearching { ProgressView().controlSize(.mini) }
                    if !model.search.text.isEmpty {
                        Button { model.search.text = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary) }
                            .help("Clear")
                            .accessibilityLabel("Clear")
                    }
                }
                .padding(.horizontal, 8).padding(.vertical, 3)
                .background(RoundedRectangle(cornerRadius: 6).fill(.white.opacity(0.14)))
                Picker("Show", selection: $search.kind) {
                    ForEach([SpotifyKind.track, .artist, .album, .playlist, .show, .episode], id: \.self) { Text($0.plural).tag($0) }
                }
                .pickerStyle(.segmented).labelsHidden().controlSize(.small)
            }
            .padding(.horizontal, 8).padding(.top, 6)
            if model.search.results == nil, model.search.failure == nil {
                SpotifyMessage(model.search.isSearching ? "Searching…" : "Type to search Spotify")
            } else {
                SpotifyRows(model: model, artwork: artwork, isRoomy: isRoomy)
            }
        }
        .onChange(of: model.search.kind) { model.select(0) }
    }
}

extension SpotifyKind {
    var plural: String {
        switch self {
        case .track: "Songs"
        case .artist: "Artists"
        case .album: "Albums"
        case .playlist: "Playlists"
        case .show: "Podcasts"
        case .episode: "Episodes"
        }
    }
}

/// A field that can be given the keyboard with the first letter already in it, without selecting that letter. The
/// arrow keys and Return work in the list while typing.
private struct SearchField: NSViewRepresentable {
    let model: SpotifyModel

    final class Coordinator: NSObject, NSTextFieldDelegate {
        let model: SpotifyModel
        var focusRequest = 0

        init(model: SpotifyModel) { self.model = model }

        func controlTextDidChange(_ notification: Notification) {
            if let field = notification.object as? NSTextField { model.search.text = field.stringValue }
        }

        func control(_ control: NSControl, textView: NSTextView, doCommandBy command: Selector) -> Bool {
            switch command {
            case #selector(NSResponder.moveUp): model.handle(.up)
            case #selector(NSResponder.moveDown): model.handle(.down)
            case #selector(NSResponder.insertNewline): model.handle(.select)
            default: false
            }
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator(model: model) }

    func makeNSView(context: Context) -> NSTextField {
        let field = NSTextField(string: model.search.text)
        field.placeholderString = "Songs, artists, podcasts…"
        field.isBordered = false
        field.drawsBackground = false
        field.focusRingType = .none
        field.usesSingleLineMode = true
        field.cell?.isScrollable = true
        field.delegate = context.coordinator
        field.setAccessibilityLabel("Search Spotify")
        return field
    }

    func updateNSView(_ field: NSTextField, context: Context) {
        if field.stringValue != model.search.text { field.stringValue = model.search.text }
        guard context.coordinator.focusRequest != model.searchFocusRequests else { return }
        context.coordinator.focusRequest = model.searchFocusRequests
        Task { // the field is in the window only after this
            field.window?.makeFirstResponder(field)
            field.currentEditor()?.selectedRange = NSRange(location: field.stringValue.utf16.count, length: 0)
        }
    }
}
