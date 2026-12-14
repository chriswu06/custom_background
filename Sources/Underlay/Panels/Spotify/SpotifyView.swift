import SwiftUI
import UnderlayCore

/// The panel: its header, a problem if there is one, and the player in the middle. On the desktop only what is playing.
struct SpotifyView: View {
    let model: SpotifyModel
    let overlay: OverlayState
    let artwork: ArtworkStore

    var body: some View {
        Group {
            if overlay.isInteractive { player } else { SpotifyOnDesktop(model: model, artwork: artwork, isShown: overlay.panel == .spotify) }
        }
        .onChange(of: model.session.phase) { model.settingsChanged() }
        .onChange(of: model.session.showsLyrics) { model.settingsChanged() }
        .onChange(of: model.feedback.notice) { _, notice in
            if let notice { AccessibilityNotification.Announcement(notice).post() }
        }
    }

    private var player: some View {
        VStack(spacing: 0) {
            PanelHeader(title: "Spotify", overlay: overlay) {
                Button { model.reload() } label: { Image(systemName: "arrow.clockwise") }
                    .disabled(model.screen == .menu || model.screen == .lyrics)
                    .help("Ask Spotify again")
                    .accessibilityLabel("Reload")
                Button { model.openSettings() } label: { Image(systemName: "gearshape") }
                    .help("Spotify settings")
                    .accessibilityLabel("Spotify settings")
            }
            if let problem = model.feedback.problem {
                ErrorBannerView(message: problem) { model.feedback.dismiss() }.help(problem)
            }
            GeometryReader { space in
                PlayerBody(model: model, artwork: artwork, layout: Layout(space.size), isShown: overlay.panel == .spotify, season: overlay.season)
                    .frame(width: space.size.width, height: space.size.height)
            }
        }
    }

    /// Sizes that keep the player the same shape in a small window and on a whole screen.
    struct Layout: Equatable {
        let margin, padding, wheel: CGFloat
        let screen: CGSize
        /// Room for the season on the player.
        let isTall: Bool
        /// Room for two lines and larger covers.
        let isRoomy: Bool

        init(_ space: CGSize) {
            isTall = space.height > 560
            margin = isTall ? 26 : 6
            padding = isTall ? 18 : 10
            wheel = min(max(WheelGeometry.minDiameter, space.height * 0.34), 240).rounded()
            let width = min(space.width - 2 * (margin + padding), 600)
            let height = space.height - 2 * margin - 3 * padding - wheel
            screen = CGSize(width: width, height: max(100, min(height, width * 0.75)).rounded())
            isRoomy = screen.height >= 280
        }
    }
}

/// The player's body, with the screen above the wheel: glass in the light of the cover and the season.
private struct PlayerBody: View {
    let model: SpotifyModel
    let artwork: ArtworkStore
    let layout: SpotifyView.Layout
    let isShown: Bool
    let season: Season?
    @State private var tone = ArtworkColor.spotifyBlack
    @Environment(\.colorScheme) private var scheme

    private var cover: URL? { model.player.playback?.item?.artwork }
    private var radius: CGFloat { layout.padding + 14 }

    var body: some View {
        VStack(spacing: layout.padding) {
            SpotifyScreenView(model: model, artwork: artwork, isRoomy: layout.isRoomy, isShown: isShown, tone: tone)
                .frame(width: layout.screen.width, height: layout.screen.height)
            ClickWheel(model: model, diameter: layout.wheel, season: season)
                .frame(width: layout.screen.width)
                .overlay(alignment: .bottomLeading) { modes }
        }
        .padding(layout.padding)
        .background { shell }
        .overlay(alignment: .top) {
            if layout.isTall, let season {
                SeasonLedge(season: season).frame(height: SeasonLedge.height).padding(.horizontal, radius * 0.6).offset(y: 1 - SeasonLedge.height)
            }
        }
        .background { glow }
        .task(id: cover) {
            let color = await artwork.load(cover)?.color ?? .spotifyBlack
            if !Task.isCancelled { withAnimation(.easeInOut(duration: 0.6)) { tone = color } }
        }
    }

    /// Beside the wheel, so they are there on every screen.
    private var modes: some View {
        let player = model.player, mode = player.playback?.repeats ?? .off, isShuffling = player.playback?.isShuffling == true
        return HStack(spacing: 8) {
            ModeButton(symbol: "shuffle", label: "Shuffle", value: isShuffling ? "On" : "Off", help: isShuffling ? "Shuffle is on" : "Shuffle is off",
                       isLit: isShuffling, isOn: player.allows(.shuffle), action: player.toggleShuffle)
            ModeButton(symbol: mode == .track ? "repeat.1" : "repeat", label: "Repeat", value: mode == .off ? "Off" : mode == .track ? "This song" : "The list",
                       help: mode == .off ? "Repeat is off" : mode == .track ? "Repeats this song" : "Repeats the playlist or album",
                       isLit: mode != .off, isOn: player.allows(.repeat), action: player.cycleRepeat)
        }
    }

    private var shell: some View {
        let shape = RoundedRectangle(cornerRadius: radius), isDark = scheme == .dark
        return shape
            .fill(LinearGradient(colors: isDark ? [.white.opacity(0.16), .white.opacity(0.06)] : [.white.opacity(0.85), .white.opacity(0.5)],
                                 startPoint: .top, endPoint: .bottom))
            .overlay { shape.fill(tone.color(1.6).opacity(isDark ? 0.22 : 0.1)) }
            .overlay {
                shape.strokeBorder(LinearGradient(colors: isDark ? [.white.opacity(0.42), .white.opacity(0.08)] : [.white, .black.opacity(0.14)],
                                                  startPoint: .top, endPoint: .bottom))
            }
            .shadow(color: .black.opacity(isDark ? 0.35 : 0.16), radius: 18, y: 8)
    }

    /// Light from behind the player, the cover's at the left and the season's at the right.
    private var glow: some View {
        // Reaches far past the player, so it ends nowhere in the window.
        let room: CGFloat = 800
        return GeometryReader { space in
            let width = space.size.width, height = space.size.height, player = CGSize(width: width - 2 * room, height: height - 2 * room)
            let reach = max(player.width, player.height) * 0.9
            let y = (room + player.height * 0.5) / height
            ZStack {
                light(tone.color(2), from: UnitPoint(x: (room + player.width * 0.12) / width, y: y), reach: reach)
                light(season.map { Color(rgb: $0.light) } ?? tone.color(1.4), from: UnitPoint(x: (room + player.width * 0.88) / width, y: y), reach: reach)
            }
        }
        .padding(-room)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func light(_ color: Color, from center: UnitPoint, reach: CGFloat) -> some View {
        let strength = scheme == .dark ? 0.5 : 0.36
        return RadialGradient(stops: [.init(color: color.opacity(strength), location: 0), .init(color: color.opacity(strength * 0.45), location: 0.5),
                                      .init(color: color.opacity(strength * 0.12), location: 0.8), .init(color: color.opacity(0), location: 1)],
                              center: center, startRadius: 0, endRadius: reach)
    }
}

private struct ModeButton: View {
    let symbol: String
    let label: String
    let value: String
    let help: String
    let isLit: Bool
    let isOn: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 14, weight: .semibold))
                .foregroundStyle(isLit ? AnyShapeStyle(.white) : AnyShapeStyle(.primary.opacity(0.75)))
                .frame(width: 34, height: 34)
                .background(isLit ? AnyShapeStyle(Color.accentColor) : AnyShapeStyle(.primary.opacity(0.1)), in: .circle)
                .contentShape(.circle)
        }
        .buttonStyle(.plain)
        .disabled(!isOn)
        .opacity(isOn ? 1 : 0.4)
        .help(help)
        .accessibilityLabel(label)
        .accessibilityValue(value)
    }
}

/// What is playing, large and without controls, for the desktop that can't be clicked.
private struct SpotifyOnDesktop: View {
    let model: SpotifyModel
    let artwork: ArtworkStore
    let isShown: Bool

    var body: some View {
        let player = model.player
        GeometryReader { space in
            let side = min(space.size.height * 0.56, space.size.width * 0.38, 460)
            Group {
                if let item = player.playback?.item {
                    HStack(spacing: side * 0.13) {
                        SpotifyArtwork(item: item, store: artwork, side: side)
                        VStack(alignment: .leading, spacing: 8) {
                            Text(item.name).font(.system(size: max(22, side * 0.1), weight: .semibold)).lineLimit(3)
                            Text(item.subtitle).font(.title2).lineLimit(2)
                            if let collection = item.collection { Text(collection).font(.title3).foregroundStyle(.secondary).lineLimit(2) }
                            if let length = item.duration, length > 0 { progress(length).padding(.top, side * 0.06) }
                        }
                        .frame(maxWidth: side * 1.2, alignment: .leading)
                    }
                } else {
                    VStack(spacing: 10) {
                        Image(systemName: "music.note").font(.system(size: 44))
                        Text("Nothing is playing").font(.title2)
                    }
                    .foregroundStyle(.secondary)
                }
            }
            .padding(24)
            .frame(width: space.size.width, height: space.size.height)
        }
    }

    private func progress(_ length: Double) -> some View {
        TimelineView(.animation(minimumInterval: 1, paused: !isShown || model.player.playback?.isPlaying != true)) { _ in
            let now = min(model.player.position, length)
            VStack(spacing: 5) {
                ProgressView(value: now / length).tint(.primary.opacity(0.7))
                HStack {
                    Text(spotifyTime(now))
                    Spacer()
                    Text(spotifyTime(length))
                }
                .font(.callout).monospacedDigit().foregroundStyle(.secondary)
            }
        }
    }
}

extension ArtworkColor {
    /// `strength` below 1 is darker, above 1 brighter.
    func color(_ strength: Double = 1) -> Color { Color(red: min(red * strength, 1), green: min(green * strength, 1), blue: min(blue * strength, 1)) }
}
