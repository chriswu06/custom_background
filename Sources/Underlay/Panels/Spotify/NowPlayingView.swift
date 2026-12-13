import SwiftUI
import UnderlayCore

/// The song that is playing, and everything that can be done with it.
struct NowPlayingView: View {
    let model: SpotifyModel
    let artwork: ArtworkStore
    let isRoomy: Bool
    let isShown: Bool

    private var player: SpotifyPlayer { model.player }

    var body: some View {
        if let playback = player.playback, let item = playback.item {
            GeometryReader { space in
                let gap: CGFloat = isRoomy ? 20 : 12
                HStack(spacing: gap) {
                    SpotifyArtwork(item: item, store: artwork, side: min(space.size.height - 2 * gap, space.size.width * 0.44))
                    VStack(alignment: .leading, spacing: isRoomy ? 14 : 5) {
                        titles(item)
                        position(item)
                        buttons(playback, item)
                        volume(playback)
                    }
                    .slidesIn()
                }
                .padding(gap)
                .frame(width: space.size.width, height: space.size.height)
            }
        } else {
            SpotifyNothingPlaying(model: model)
        }
    }

    private func titles(_ item: SpotifyItem) -> some View {
        VStack(alignment: .leading, spacing: isRoomy ? 3 : 0) {
            HStack(spacing: 6) {
                Text(item.name).font(isRoomy ? .title2.weight(.semibold) : .headline).lineLimit(isRoomy ? 2 : 1)
                if item.isExplicit { ExplicitBadge() }
            }
            .help(item.name)
            if !item.artists.isEmpty {
                Text(item.artists.joined(separator: ", ")).font(isRoomy ? .title3 : .callout).lineLimit(1).help(item.artists.joined(separator: ", "))
            }
            if let collection = item.collection {
                Text(collection).font(.callout).foregroundStyle(.secondary).lineLimit(1).help(collection)
            }
            if let device = player.playback?.device {
                Label("Playing on \(device)", systemImage: "hifispeaker").font(.caption).foregroundStyle(.secondary).lineLimit(1).help(device)
            }
        }
    }

    private func position(_ item: SpotifyItem) -> some View {
        TimelineView(.animation(minimumInterval: 0.5, paused: !isShown || player.playback?.isPlaying != true)) { _ in
            let now = player.position, length = item.duration ?? 0
            HStack(spacing: 8) {
                Text(spotifyTime(now))
                SpotifySlider(label: "Position", value: length > 0 ? now / length : 0, valueText: "\(spotifyTime(now)) of \(spotifyTime(length))",
                              step: length > 0 ? 15 / length : 0, isOn: player.allows(.seek) && length > 0) { fraction, isDone in
                    if isDone { player.seek(to: fraction * length) }
                }
                Text(item.duration.map { "-" + spotifyTime($0 - now) } ?? "")
            }
            .font(.caption).monospacedDigit().foregroundStyle(.secondary)
        }
    }

    private func buttons(_ playback: SpotifyPlayback, _ item: SpotifyItem) -> some View {
        HStack(spacing: isRoomy ? 14 : 8) {
            if item.kind == .episode {
                button("gobackward.15", "Back 15 seconds", isOn: player.allows(.seek)) { player.skip(by: -15) }
                button("goforward.15", "Forward 15 seconds", isOn: player.allows(.seek)) { player.skip(by: 15) }
            }
            button("shuffle", playback.isShuffling ? "Shuffle is on" : "Shuffle is off", isLit: playback.isShuffling, isOn: player.allows(.shuffle)) {
                player.toggleShuffle()
            }
            button(playback.repeats == .track ? "repeat.1" : "repeat", repeatText(playback.repeats), isLit: playback.repeats != .off,
                   isOn: player.allows(.repeat)) { player.cycleRepeat() }
            if item.id != nil {
                let isSaved = model.library.isSaved(item) == true
                Button { model.toggleSaved(item) } label: {
                    Image(nsImage: isSaved ? SpotifyMarks.added : SpotifyMarks.add).resizable().frame(width: 18, height: 18)
                        .frame(width: 28, height: 24).contentShape(Rectangle())
                }
                .help(item.kind == .episode ? (isSaved ? "Remove from saved episodes" : "Save episode") : isSaved ? "Remove from Liked Songs" : "Add to Liked Songs")
                .accessibilityLabel(item.kind == .episode ? "Saved" : "Liked")
                .accessibilityValue(isSaved ? "On" : "Off")
            }
            if model.session.showsLyrics, item.kind == .track { button("quote.bubble", "Lyrics") { model.open(.lyrics) } }
            Spacer(minLength: 0)
            if model.session.service != nil { SpotifyItemMenu(model: model, item: item, index: nil) }
        }
    }

    private func repeatText(_ mode: SpotifyRepeat) -> String {
        switch mode {
        case .off: "Repeat is off"
        case .context: "Repeat is on"
        case .track: "Repeats this song"
        }
    }

    private func button(_ symbol: String, _ label: String, isLit: Bool = false, isOn: Bool = true, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 14, weight: isLit ? .bold : .regular))
                .foregroundStyle(isLit ? .black : .white)
                .frame(width: 28, height: 24)
                .background(RoundedRectangle(cornerRadius: 6).fill(.white.opacity(isLit ? 0.9 : 0)))
                .contentShape(Rectangle())
        }
        .disabled(!isOn)
        .opacity(isOn ? 1 : 0.4)
        .help(label)
        .accessibilityLabel(label)
    }

    @ViewBuilder private func volume(_ playback: SpotifyPlayback) -> some View {
        if let volume = playback.volume {
            HStack(spacing: 8) {
                Image(systemName: "speaker.fill").accessibilityHidden(true)
                SpotifySlider(label: "Volume", value: Double(volume) / 100, valueText: "\(volume) percent", step: 0.05, isOn: player.allows(.volume)) {
                    fraction, _ in player.setVolume(Int((fraction * 100).rounded()))
                }
                Image(systemName: "speaker.wave.3.fill").accessibilityHidden(true)
            }
            .font(.caption).foregroundStyle(.secondary)
        }
    }
}

/// A thin bar that takes clicks and drags.
struct SpotifySlider: View {
    let label: String
    /// From 0 to 1, like everything here.
    let value: Double
    let valueText: String
    let step: Double
    let isOn: Bool
    let changed: (_ value: Double, _ isDone: Bool) -> Void
    @State private var dragged: Double?

    var body: some View {
        GeometryReader { space in
            let shown = min(max(0, dragged ?? value), 1), width = max(1, space.size.width)
            ZStack(alignment: .leading) {
                Capsule().fill(.white.opacity(0.25)).frame(height: 4)
                Capsule().fill(.white).frame(width: width * shown, height: 4)
                Circle().fill(.white).frame(width: 10, height: 10).offset(x: (width - 10) * shown).opacity(isOn ? 1 : 0)
            }
            .frame(height: space.size.height)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0).onChanged {
                let place = min(max(0, $0.location.x / width), 1)
                dragged = place
                changed(place, false)
            }.onEnded {
                changed(min(max(0, $0.location.x / width), 1), true)
                dragged = nil
            }, isEnabled: isOn)
        }
        .frame(height: 16)
        .accessibilityElement()
        .accessibilityLabel(label)
        .accessibilityValue(valueText)
        .accessibilityAdjustableAction { direction in
            guard isOn else { return }
            changed(min(max(0, value + (direction == .increment ? step : -step)), 1), true)
        }
    }
}
