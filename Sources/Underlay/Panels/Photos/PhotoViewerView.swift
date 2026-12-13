import AVKit
import SwiftUI
import UnderlayCore

/// One photo or video, as large as it fits.
struct PhotoViewerView: View {
    let model: PhotosModel
    let viewer: PhotoViewer
    let zoomer: PhotoZoomer
    private var text: PhotoText { .current }

    var body: some View {
        if let item = viewer.item {
            VStack(spacing: 0) {
                ZStack {
                    content(item)
                    status
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                infoBar(item)
            }
        }
    }

    @ViewBuilder private func content(_ item: PhotoItem) -> some View {
        if let player = viewer.player {
            VideoView(player: player).accessibilityLabel(text.spoken(item))
        } else {
            PhotoZoomView(model: model, viewer: viewer, zoomer: zoomer, item: item, image: viewer.picture, motion: viewer.motion,
                          spoken: text.spoken(item))
        }
    }

    @ViewBuilder private var status: some View {
        if let problem = viewer.problem {
            VStack(spacing: 10) {
                Text(problem).multilineTextAlignment(.center).frame(maxWidth: 340)
                Button("Try Again") { viewer.retry() }
            }
            .padding(16)
            .background(.regularMaterial, in: .rect(cornerRadius: 12))
        } else if let progress = viewer.progress {
            VStack(spacing: 6) {
                ProgressView(value: progress).frame(width: 180)
                Text("Downloading from iCloud…").font(.callout)
            }
            .padding(14)
            .background(.regularMaterial, in: .rect(cornerRadius: 12))
            .frame(maxHeight: .infinity, alignment: .bottom)
            .padding(.bottom, 16)
        } else if viewer.picture == nil, viewer.player == nil {
            ProgressView().controlSize(.small).accessibilityLabel("Loading")
        }
    }

    private func infoBar(_ item: PhotoItem) -> some View {
        HStack(spacing: 12) {
            Text(text.info(item)).lineLimit(1)
            if item.isFavorite {
                Image(systemName: "heart.fill").foregroundStyle(.secondary).help("Favorite").accessibilityLabel("Favorite")
            }
            Spacer(minLength: 8)
            if item.kind == .livePhoto {
                Button { viewer.togglePlay() } label: { Image(systemName: "livephoto.play") }
                    .help("Play the Live Photo (Space), or hold the mouse button on it")
                    .accessibilityLabel("Play Live Photo")
            }
            if !item.isVideo {
                Button { _ = zoomer.zoom(larger: false) } label: { Image(systemName: "minus.magnifyingglass") }
                    .disabled(!zoomer.isZoomed)
                    .help("Smaller (⌘−)")
                    .accessibilityLabel("Zoom out")
                Button { _ = zoomer.zoom(larger: true) } label: { Image(systemName: "plus.magnifyingglass") }
                    .disabled(zoomer.isAtLimit)
                    .help("Larger (⌘+)")
                    .accessibilityLabel("Zoom in")
            }
            Button { model.copy(item) } label: { Image(systemName: "doc.on.doc") }
                .help("Copy (⌘C)")
                .accessibilityLabel("Copy")
            Button("Show in Photos") { model.showInPhotos(item) }.fixedSize()
        }
        .buttonStyle(.borderless)
        .padding(.horizontal, 16)
        .frame(height: 36)
    }
}

/// The system's player with its normal controls.
private struct VideoView: NSViewRepresentable {
    let player: AVPlayer

    func makeNSView(context: Context) -> AVPlayerView {
        let view = AVPlayerView()
        view.controlsStyle = .floating
        view.updatesNowPlayingInfoCenter = false // the media keys stay with the music
        view.allowsPictureInPicturePlayback = false
        return view
    }

    func updateNSView(_ view: AVPlayerView, context: Context) {
        if view.player !== player { view.player = player }
    }

    static func dismantleNSView(_ view: AVPlayerView, coordinator: ()) { view.player = nil }
}
