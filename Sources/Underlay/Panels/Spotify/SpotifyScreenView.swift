import SwiftUI
import UnderlayCore

extension EnvironmentValues {
    /// How far the text of a new screen still has to slide. Covers stay where they are: Spotify wants them not animated.
    @Entry var screenSlide: CGFloat = 0
}

extension View {
    /// Slides in with a new screen.
    func slidesIn() -> some View { modifier(SlideIn()) }
}

private struct SlideIn: ViewModifier {
    @Environment(\.screenSlide) private var slide
    func body(content: Content) -> some View { content.offset(x: slide).opacity(1 - Double(abs(slide)) / 50) }
}

/// The player's screen. It is dark in light mode too, in a color of the cover, so that white text is always easy to read.
struct SpotifyScreenView: View {
    let model: SpotifyModel
    let artwork: ArtworkStore
    let isRoomy: Bool
    let isShown: Bool
    /// A dark color of the cover.
    let tone: ArtworkColor
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: 0) {
            SpotifyTitleBar(model: model, isRoomy: isRoomy)
            Divider()
            content.frame(maxWidth: .infinity, maxHeight: .infinity).id(model.level.id)
        }
        .keyframeAnimator(initialValue: 0, trigger: reduceMotion ? 0 : model.level.id) { content, slide in
            content.environment(\.screenSlide, slide)
        } keyframes: { _ in
            MoveKeyframe(model.wentForward ? 44 : -44)
            CubicKeyframe(0, duration: 0.2)
        }
        .background(LinearGradient(colors: [tone.color(), tone.color(0.55)], startPoint: .topLeading, endPoint: .bottomTrailing))
        .clipShape(RoundedRectangle(cornerRadius: 14))
        .overlay {
            RoundedRectangle(cornerRadius: 14)
                .strokeBorder(LinearGradient(colors: [.white.opacity(0.3), .white.opacity(0.06)], startPoint: .top, endPoint: .bottom))
        }
        .environment(\.colorScheme, .dark)
        .buttonStyle(.plain)
    }

    @ViewBuilder private var content: some View {
        if model.needsSetup {
            SpotifySetupView(model: model)
        } else {
            switch model.screen {
            case .menu: SpotifyMenuView(model: model, artwork: artwork, isRoomy: isRoomy)
            case .nowPlaying: NowPlayingView(model: model, artwork: artwork, isRoomy: isRoomy, isShown: isShown)
            case .lyrics: LyricsView(model: model, isRoomy: isRoomy, isShown: isShown)
            case .search: SpotifySearchView(model: model, artwork: artwork, isRoomy: isRoomy)
            case .editPlaylist(let playlist, let adding): PlaylistForm(model: model, isNew: playlist == nil, adding: adding)
            case .confirmRemoval(let playlist):
                VStack(spacing: 8) {
                    Text("Remove “\(playlist.name)” from your library? Spotify has no way to delete a playlist, so it can still be found by its link.")
                        .font(.callout).multilineTextAlignment(.center).padding(.horizontal, 24).padding(.top, 10).slidesIn()
                    SpotifyRows(model: model, artwork: artwork, isRoomy: isRoomy)
                }
            default: SpotifyRows(model: model, artwork: artwork, isRoomy: isRoomy)
            }
        }
    }
}

/// The title, which makes room for a short notice, between the way back and what is going on.
private struct SpotifyTitleBar: View {
    let model: SpotifyModel
    let isRoomy: Bool

    private var title: String {
        if model.moving != nil { return "Turn the wheel, then press the center" }
        if let notice = model.feedback.notice { return notice }
        if model.screen == .nowPlaying, let device = model.player.playback?.device { return "Playing on \(device)" }
        return model.screen.title
    }

    var body: some View {
        ZStack {
            Text(title).font(.callout.weight(.semibold)).lineLimit(1).truncationMode(.tail).help(title).slidesIn()
                .padding(.horizontal, 66)
            HStack(spacing: 8) {
                if model.levels.count > 1 {
                    Button { model.back() } label: {
                        Image(systemName: "chevron.left").fontWeight(.semibold).frame(width: 28, height: 24).contentShape(Rectangle())
                    }
                    .help("Back")
                    .accessibilityLabel("Back")
                }
                Spacer()
                if case .contents(let item) = model.screen { SpotifyItemMenu(model: model, item: item, index: nil) }
                if let playback = model.player.playback {
                    Image(systemName: playback.isPlaying ? "play.fill" : "pause.fill").font(.caption2).foregroundStyle(.secondary)
                        .accessibilityLabel(playback.isPlaying ? "Playing" : "Paused")
                }
            }
            .padding(.leading, 4)
            .padding(.trailing, 10)
        }
        .frame(height: isRoomy ? 30 : 24)
    }
}

/// The menu, beside what is playing.
private struct SpotifyMenuView: View {
    let model: SpotifyModel
    let artwork: ArtworkStore
    let isRoomy: Bool

    var body: some View {
        GeometryReader { space in
            HStack(spacing: 0) {
                SpotifyRows(model: model, artwork: artwork, isRoomy: isRoomy).frame(width: space.size.width * 0.5)
                Divider()
                side(CGSize(width: space.size.width * 0.5 - 1, height: space.size.height))
            }
        }
    }

    @ViewBuilder private func side(_ size: CGSize) -> some View {
        if let item = model.player.playback?.item {
            let textHeight: CGFloat = isRoomy ? 46 : 38
            Button { model.open(.nowPlaying) } label: {
                VStack(spacing: 6) {
                    SpotifyArtwork(item: item, store: artwork, side: max(40, min(size.width - 32, size.height - textHeight - 22)))
                    VStack(spacing: 1) {
                        Text(item.name).font(.callout.weight(.medium)).lineLimit(1)
                        Text(item.isPlayedAlone && item.kind == .track ? item.subtitle : item.collection ?? "")
                            .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    }
                    .frame(height: textHeight - 6)
                }
                .padding(.horizontal, 12)
                .frame(width: size.width, height: size.height)
                .contentShape(Rectangle())
            }
            .help("\(item.name)\n\(item.subtitle)")
            .accessibilityLabel("Now playing: \(item.name), \(item.subtitle)")
        } else {
            SpotifyNothingPlaying(model: model).frame(width: size.width, height: size.height)
        }
    }
}

/// Why nothing is playing, and what to do about it.
struct SpotifyNothingPlaying: View {
    let model: SpotifyModel

    var body: some View {
        let player = model.player
        if let playback = player.playback, playback.item == nil {
            SpotifyMessage("Advertisement", detail: "Your music goes on after it.")
        } else if !player.hasLooked && player.isPermitted {
            ProgressView().controlSize(.small)
        } else if player.isStartingApp {
            VStack(spacing: 10) {
                ProgressView().controlSize(.small)
                Text("Starting Spotify in the background…").font(.callout).foregroundStyle(.secondary)
            }
        } else if player.appStatus == .notInstalled {
            SpotifyMessage("Spotify isn't on this Mac", detail: "Install it to play music here.", button: "GET SPOTIFY FREE") { model.openDownloadPage() }
        } else if player.appStatus == .closed {
            SpotifyMessage("Nothing is playing", detail: "Press play. If no other device is in use, Spotify starts on this Mac, without a window.", button: "Play") { player.togglePlay() }
        } else if !player.isPermitted {
            SpotifyMessage("Underlay isn't allowed to control Spotify", detail: "Turn on Spotify below Underlay in Privacy & Security → Automation.",
                           button: "Open System Settings") { model.openPermissions() }
        } else {
            SpotifyMessage("Nothing is playing", detail: "Press play, or choose something from a list.")
        }
    }
}

/// A short message in the middle of the screen, with one thing to do.
struct SpotifyMessage: View {
    let title: String
    let detail: String?
    let button: String?
    let action: () -> Void

    init(_ title: String, detail: String? = nil, button: String? = nil, action: @escaping () -> Void = {}) {
        (self.title, self.detail, self.button, self.action) = (title, detail, button, action)
    }

    var body: some View {
        VStack(spacing: 6) {
            Text(title).font(.callout.weight(.semibold))
            if let detail { Text(detail).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true) }
            if let button { Button(button, action: action).buttonStyle(.bordered).padding(.top, 2) }
        }
        .multilineTextAlignment(.center)
        .padding(.horizontal, 20)
        .frame(maxWidth: 420, maxHeight: .infinity)
        .slidesIn()
    }
}
