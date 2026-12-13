import SwiftUI
import UnderlayCore

/// The words of the song, moving along with it.
struct LyricsView: View {
    let model: SpotifyModel
    let isRoomy: Bool
    let isShown: Bool

    var body: some View {
        if model.player.playback?.item == nil {
            SpotifyNothingPlaying(model: model)
        } else {
            switch model.lyrics.state {
            case .idle, .loading: ProgressView().controlSize(.small)
            case .timed(let timed): TimedLyricsView(model: model, timed: timed, isRoomy: isRoomy, isShown: isShown)
            case .plain(let lines): plain(lines)
            case .instrumental: SpotifyMessage("Instrumental", detail: "This one has no words.")
            case .notFound: SpotifyMessage("No lyrics found", detail: "LRCLIB doesn't have this song.")
            case .podcast: SpotifyMessage("Podcasts have no lyrics")
            case .failed(let reason): SpotifyMessage("Couldn't get the lyrics", detail: reason, button: "Try Again") { model.lyrics.tryAgain() }
            }
        }
    }

    private func plain(_ lines: [String]) -> some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(spacing: isRoomy ? 8 : 4) {
                    Text("These lyrics have no times, so scroll by hand.").font(.caption).foregroundStyle(.secondary).padding(.bottom, 4)
                    ForEach(Array(lines.enumerated()), id: \.offset) { index, line in
                        Text(line.isEmpty ? " " : line).font(isRoomy ? .title3 : .body).multilineTextAlignment(.center).id(index)
                    }
                    LyricsSource()
                }
                .frame(maxWidth: .infinity).padding(12).slidesIn()
            }
            .onChange(of: model.lyricsLine) { _, line in if let line { proxy.scrollTo(line, anchor: .top) } }
        }
    }
}

private struct LyricsSource: View {
    var body: some View { Text("Lyrics from LRCLIB").font(.caption).foregroundStyle(.secondary).padding(.top, 10) }
}

private struct TimedLyricsView: View {
    let model: SpotifyModel
    let timed: TimedLyrics
    let isRoomy: Bool
    let isShown: Bool
    /// True while the user's own scrolling decides what is in view.
    @State private var isHandScrolled = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// What decides where to scroll.
    private struct Aim: Equatable { let line: Int, turns: Int, isFollowing: Bool }

    var body: some View {
        TimelineView(.animation(minimumInterval: 0.2, paused: !isShown || model.player.playback?.isPlaying != true)) { _ in
            let current = timed.index(at: model.player.position)
            let target = model.lyricsLine ?? current ?? 0
            ScrollViewReader { proxy in
                GeometryReader { space in
                    ScrollView {
                        VStack(spacing: 0) {
                            ForEach(Array(timed.lines.enumerated()), id: \.offset) { index, line in row(line, index, current).id(index) }
                            LyricsSource()
                        }
                        // So that the first and the last line can be in the middle too.
                        .padding(.vertical, space.size.height / 2 - 16)
                        .padding(.horizontal, 12)
                        .frame(maxWidth: .infinity)
                        .background(HandScrolling { isHandScrolled = true; model.stopFollowing() })
                        .slidesIn()
                    }
                }
                .onAppear { proxy.scrollTo(target, anchor: .center) }
                .onChange(of: Aim(line: target, turns: model.lyricsTurns, isFollowing: model.lyricsLine == nil)) { before, now in
                    if now.isFollowing || now.turns != before.turns { isHandScrolled = false } else if isHandScrolled { return }
                    // Only the song moves the lyrics softly; quick turns of the wheel would cut each other's animation off.
                    withAnimation(reduceMotion || now.turns != before.turns ? nil : .easeInOut(duration: 0.3)) {
                        proxy.scrollTo(now.line, anchor: .center)
                    }
                }
            }
        }
        .overlay(alignment: .bottomTrailing) {
            if model.lyricsLine != nil {
                Button { model.followSong() } label: {
                    Label("Back to now", systemImage: "arrow.uturn.backward").font(.callout.weight(.medium))
                        .padding(.horizontal, 12).padding(.vertical, 5)
                        .background(Capsule().fill(.white)).foregroundStyle(.black)
                }
                .padding(8)
            }
        }
    }

    private func row(_ line: TimedLyrics.Line, _ index: Int, _ current: Int?) -> some View {
        let isCurrent = index == current, isChosen = index == model.lyricsLine && !isHandScrolled
        return Button { model.seek(toLine: index) } label: {
            Text(line.text.isEmpty ? "♪" : line.text)
                .font(isRoomy ? .title2 : .title3).fontWeight(.semibold)
                .foregroundStyle(.white.opacity(isCurrent ? 1 : 0.5))
                .multilineTextAlignment(.center)
                .padding(.vertical, isRoomy ? 7 : 4).padding(.horizontal, 10)
                .background(RoundedRectangle(cornerRadius: 6).fill(.white.opacity(isChosen ? 0.18 : 0)))
                .frame(maxWidth: .infinity)
                .contentShape(Rectangle())
        }
        .help("Go to \(spotifyTime(line.start))")
        .accessibilityLabel(line.text.isEmpty ? "Pause" : line.text)
        .accessibilityAddTraits(isCurrent ? .isSelected : [])
    }
}

/// Tells when the user scrolls, which SwiftUI on macOS 14 doesn't tell apart from its own scrolling.
private struct HandScrolling: NSViewRepresentable {
    let began: () -> Void

    final class Probe: NSView {
        var began: () -> Void = {}
        private var observers: [any NSObjectProtocol] = []

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            observers.forEach(NotificationCenter.default.removeObserver)
            observers = []
            guard window != nil, let scrollView = enclosingScrollView else { return }
            for name in [NSScrollView.willStartLiveScrollNotification, NSScrollView.didLiveScrollNotification] {
                observers.append(NotificationCenter.default.addObserver(forName: name, object: scrollView, queue: .main) { [weak self] _ in
                    MainActor.assumeIsolated { self?.began() }
                })
            }
        }
    }

    func makeNSView(context: Context) -> Probe { Probe() }
    func updateNSView(_ view: Probe, context: Context) { view.began = began }
}
