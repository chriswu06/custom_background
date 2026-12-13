import SwiftUI
import UnderlayCore

/// The panel: its header, a problem if there is one, and the player in the middle.
struct SpotifyView: View {
    let model: SpotifyModel
    let overlay: OverlayState
    let artwork: ArtworkStore

    var body: some View {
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
                PlayerBody(model: model, artwork: artwork, layout: Layout(space.size), isShown: overlay.panel == .spotify)
                    .frame(width: space.size.width, height: space.size.height)
            }
        }
        .onChange(of: model.session.phase) { model.settingsChanged() }
        .onChange(of: model.session.showsLyrics) { model.settingsChanged() }
        .onChange(of: model.feedback.notice) { _, notice in
            if let notice { AccessibilityNotification.Announcement(notice).post() }
        }
    }

    /// Sizes that keep the player the same shape in a small window and on a whole screen.
    struct Layout: Equatable {
        let margin, padding, wheel: CGFloat
        let screen: CGSize
        /// Room for two lines and larger covers.
        let isRoomy: Bool

        init(_ space: CGSize) {
            let isTall = space.height > 560
            margin = isTall ? 16 : 6
            padding = isTall ? 16 : 10
            wheel = min(max(WheelGeometry.minDiameter, space.height * 0.34), 240).rounded()
            let width = min(space.width - 2 * (margin + padding), 600)
            let height = space.height - 2 * margin - 3 * padding - wheel
            screen = CGSize(width: width, height: max(100, min(height, width * 0.75)).rounded())
            isRoomy = screen.height >= 280
        }
    }
}

/// The player's body, with the screen above the wheel.
private struct PlayerBody: View {
    let model: SpotifyModel
    let artwork: ArtworkStore
    let layout: SpotifyView.Layout
    let isShown: Bool
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        VStack(spacing: layout.padding) {
            SpotifyScreenView(model: model, artwork: artwork, isRoomy: layout.isRoomy, isShown: isShown)
                .frame(width: layout.screen.width, height: layout.screen.height)
            HStack(spacing: 0) {
                logo.frame(maxWidth: .infinity)
                ClickWheel(model: model, diameter: layout.wheel)
                link.frame(maxWidth: .infinity)
            }
            .frame(width: layout.screen.width)
        }
        .padding(layout.padding)
        .background {
            RoundedRectangle(cornerRadius: layout.padding + 10)
                .fill(LinearGradient(colors: scheme == .dark ? [Color(white: 0.22), Color(white: 0.16)] : [.white, Color(white: 0.93)],
                                     startPoint: .top, endPoint: .bottom))
                .overlay { RoundedRectangle(cornerRadius: layout.padding + 10).strokeBorder(.primary.opacity(0.14)) }
                .shadow(color: .black.opacity(0.18), radius: 8, y: 3)
        }
    }

    private var logo: some View {
        let width: CGFloat = layout.isRoomy ? 112 : 92
        return Image(nsImage: scheme == .dark ? SpotifyMarks.whiteLogo : SpotifyMarks.blackLogo)
            .resizable().frame(width: width, height: width / SpotifyMarks.logoAspect)
            .padding(width / SpotifyMarks.logoAspect / 2) // the clear space Spotify asks for
            .accessibilityLabel("Spotify")
    }

    @ViewBuilder private var link: some View {
        if model.player.appStatus == .notInstalled {
            Button("GET SPOTIFY FREE") { model.openDownloadPage() }.help("Opens Spotify's download page")
        } else {
            Button("OPEN SPOTIFY") { model.openInSpotify() }.help("Shows this in the Spotify app")
        }
    }
}
