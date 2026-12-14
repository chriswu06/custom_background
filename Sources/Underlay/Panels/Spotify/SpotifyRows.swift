import SwiftUI
import UnderlayCore

/// The list on screen, with the selected row always in view.
struct SpotifyRows: View {
    let model: SpotifyModel
    let artwork: ArtworkStore
    let isRoomy: Bool

    var body: some View {
        let rows = model.rows, selection = model.selection
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(Array(rows.enumerated()), id: \.element.id) { index, row in
                        SpotifyRowView(model: model, artwork: artwork, row: row, index: index, isSelected: index == selection, isRoomy: isRoomy)
                    }
                    footer(isEmpty: rows.isEmpty)
                }
                .padding(6)
            }
            .onAppear { if rows.indices.contains(selection) { proxy.scrollTo(rows[selection].id, anchor: .center) } }
            .onChange(of: rows.indices.contains(selection) ? rows[selection].id : nil) { _, id in if let id { proxy.scrollTo(id) } }
            .onChange(of: selection) { if rows.indices.contains(selection) { proxy.scrollTo(rows[selection].id) } }
        }
    }

    // MARK: Below the last row

    @ViewBuilder private func footer(isEmpty: Bool) -> some View {
        if model.screen == .devices {
            if model.devices == nil { loading }
            if model.devices?.isEmpty == true { note("No devices found. Open Spotify on one of them, then reload.") }
        } else if model.screen == .search, let failure = model.search.failure {
            failed(failure)
        } else if let list = model.list {
            if let failure = list.failure {
                if isOthersPlaylist {
                    note("Spotify shows other apps only the songs of playlists you own. You can still play this one, or open it in Spotify.")
                } else {
                    failed(failure)
                }
            } else if list.hasMore {
                loading.onAppear { model.loadMore() }
            } else if list.entries.isEmpty {
                note(emptyText)
            } else if list.isCutOff {
                Button("See more in Spotify") { model.openInSpotify() }.buttonStyle(.link).padding(8)
            }
        }
    }

    private var isOthersPlaylist: Bool {
        if case .contents(let item) = model.screen { item.kind == .playlist && !model.library.canEdit(item) } else { false }
    }

    private var loading: some View { ProgressView().controlSize(.small).padding(10).frame(maxWidth: .infinity) }

    private func note(_ text: String) -> some View {
        Text(text).font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.center).padding(14).frame(maxWidth: .infinity).slidesIn()
    }

    private func failed(_ error: any Error) -> some View {
        VStack(spacing: 6) {
            Text(spotifyMessage(for: error)).font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.center)
            Button("Try Again") { model.reload() }.buttonStyle(.bordered)
        }
        .padding(14).frame(maxWidth: .infinity)
    }

    private var emptyText: String {
        switch model.screen {
        case .search: "Nothing found."
        case .playlists, .addToPlaylist: "You have no playlists yet."
        case .likedSongs: "Songs you like appear here."
        case .albums: "Albums you save appear here."
        case .artists: "Artists you follow appear here."
        case .podcasts: "Podcasts you follow appear here."
        case .episodes: "Episodes you save appear here."
        case .queue: "Nothing comes next."
        default: "Nothing here yet."
        }
    }
}

/// One line of a list.
struct SpotifyRowView: View {
    let model: SpotifyModel
    let artwork: ArtworkStore
    let row: SpotifyRow
    let index: Int
    let isSelected: Bool
    let isRoomy: Bool
    @State private var isHovered = false

    private var item: SpotifyItem? { if case .item(let entry) = row { entry.item } else { nil } }
    private var isMoving: Bool { model.moving != nil && isSelected }

    var body: some View {
        HStack(spacing: 8) {
            if let item { SpotifyArtwork(item: item, store: artwork, side: isRoomy ? 36 : 20) }
            HStack(spacing: 8) {
                if let symbol { Image(systemName: symbol).frame(width: isRoomy ? 22 : 18) }
                texts
                Spacer(minLength: 6)
                trailing
            }
            .slidesIn()
            if let item, isSelected || isHovered { SpotifyItemMenu(model: model, item: item, index: index) }
        }
        .padding(.horizontal, 8)
        .frame(height: isRoomy ? (item == nil ? 32 : 44) : 24)
        .foregroundStyle(isSelected ? AnyShapeStyle(.black) : AnyShapeStyle(.white))
        .background(RoundedRectangle(cornerRadius: 8).fill(.white.opacity(isSelected ? 0.92 : isHovered ? 0.1 : 0)))
        .environment(\.colorScheme, isSelected ? .light : .dark)
        .opacity(isAvailable ? 1 : 0.5)
        .contentShape(Rectangle())
        .onHover { isHovered = $0 }
        .onTapGesture { model.click(index) }
        .contextMenu { if let item { SpotifyItemActions(model: model, item: item, index: index) } }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spokenText)
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
        .accessibilityAction { model.click(index) }
        .accessibilityActions { if let item { SpotifyItemActions(model: model, item: item, index: index) } }
    }

    /// For VoiceOver: what the line shows.
    private var spokenText: String {
        var parts = [row.title]
        if let item {
            if item.isExplicit { parts.append("explicit") }
            if !item.subtitle.isEmpty { parts.append(item.subtitle) }
            if item.isPlayedAlone, item.uri == model.player.playback?.item?.uri { parts.append("playing") }
        }
        if case .device(let device) = row, device.isActive { parts.append("in use") }
        if !isAvailable { parts.append("not available") }
        return parts.joined(separator: ", ")
    }

    private var isAvailable: Bool {
        switch row {
        case .item(let entry): entry.item.isPlayable
        case .device(let device): device.id != nil && !device.isRestricted
        default: true
        }
    }

    private var symbol: String? {
        switch row {
        case .newPlaylist, .addSongToQueue: "plus"
        case .playAll: "play.fill"
        case .device(let device):
            switch device.type.lowercased() {
            case "computer": "desktopcomputer"
            case "smartphone": "iphone"
            case "tablet": "ipad"
            case "tv": "tv"
            default: "hifispeaker"
            }
        default: nil
        }
    }

    @ViewBuilder private var texts: some View {
        let name = row.title
        if let item, !item.subtitle.isEmpty {
            let layout = isRoomy ? AnyLayout(VStackLayout(alignment: .leading, spacing: 1)) : AnyLayout(HStackLayout(spacing: 6))
            layout {
                HStack(spacing: 5) {
                    Text(name).lineLimit(1)
                    if item.isExplicit { ExplicitBadge() }
                }
                .layoutPriority(1)
                Text(item.subtitle).font(isRoomy ? .caption : .callout).foregroundStyle(.secondary).lineLimit(1)
            }
            .help("\(name)\n\(item.subtitle)")
        } else {
            Text(name).lineLimit(1).help(name)
        }
    }

    @ViewBuilder private var trailing: some View {
        if isMoving {
            Image(systemName: "arrow.up.arrow.down")
        } else if let item, item.isPlayedAlone {
            if item.uri == model.player.playback?.item?.uri {
                Image(systemName: "speaker.wave.2.fill").font(.caption).accessibilityLabel("Playing")
            }
            if let duration = item.duration { Text(spotifyTime(duration)).font(.caption).monospacedDigit().foregroundStyle(.secondary) }
        } else if case .device(let device) = row {
            if device.isActive { Image(systemName: "checkmark").accessibilityLabel("In use") }
        } else if opensAList {
            Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(.secondary).accessibilityHidden(true)
        }
    }

    private var opensAList: Bool {
        switch row {
        case .screen: true
        case .item: if case .addToPlaylist = model.screen { false } else { true }
        default: false
        }
    }
}

/// Spotify's rules ask for this mark on explicit songs.
struct ExplicitBadge: View {
    var body: some View {
        Text("E").font(.system(size: 9, weight: .bold)).frame(width: 13, height: 13)
            .background(RoundedRectangle(cornerRadius: 2.5).fill(.primary.opacity(0.22)))
            .help("Explicit")
            .accessibilityLabel("Explicit")
    }
}

/// The "…" button with what can be done with an item.
struct SpotifyItemMenu: View {
    let model: SpotifyModel
    let item: SpotifyItem
    let index: Int?

    var body: some View {
        Menu {
            SpotifyItemActions(model: model, item: item, index: index)
        } label: {
            Image(systemName: "ellipsis").frame(width: 24, height: 20).contentShape(Rectangle())
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
        .help("More")
        .accessibilityLabel("More for \(item.name)")
    }
}

struct SpotifyItemActions: View {
    let model: SpotifyModel
    let item: SpotifyItem
    let index: Int?

    var body: some View {
        ForEach(Array(model.actions(for: item).enumerated()), id: \.offset) { number, group in
            if number > 0 { Divider() }
            ForEach(group, id: \.self) { action in
                Button(action.title(for: item)) { model.perform(action, on: item, at: index) }
            }
        }
    }
}
