import AVFoundation
import Foundation
import Observation

/// The one photo or video that is shown large.
@MainActor @Observable
public final class PhotoViewer {
    /// Nil while the grid is on screen.
    public private(set) var item: PhotoItem?
    public private(set) var index = 0
    /// A rough picture first, then the real one.
    public private(set) var picture: CGImage?
    /// The video of the item, once it is there.
    public private(set) var player: AVPlayer?
    /// How much of the original is downloaded, only during a download.
    public private(set) var progress: Double?
    /// Why the item can't be shown as it should be.
    public private(set) var problem: String?
    /// The moving part of a Live Photo, while it plays.
    public private(set) var motion: AVPlayer?

    public var isOpen: Bool { item != nil }
    var motionIsLoaded: Bool { motionFile != nil }
    public var count: Int { list?.count ?? 0 }
    public var hasPrevious: Bool { isOpen && index > 0 }
    public var hasNext: Bool { isOpen && index < count - 1 }

    /// The longer side of the space for the picture, in pixels.
    @ObservationIgnored public var spacePixels = 1600 {
        didSet { if spacePixels > oldValue, item != nil { loadMore() } }
    }

    @ObservationIgnored private let source: any PhotoSource
    @ObservationIgnored private let files: PhotoFiles
    @ObservationIgnored private var list: (any PhotoList)?
    @ObservationIgnored private var loading: Task<Void, Never>?
    @ObservationIgnored private var preview: PhotoRequest?
    /// What the picture was last asked for with; nil for the whole size.
    @ObservationIgnored private var askedPixels: Int? = 0
    @ObservationIgnored private var motionLoading: Task<Void, Never>?
    @ObservationIgnored private var motionFile: URL?
    @ObservationIgnored private var wantsMotion = false
    @ObservationIgnored private var motionEnd: (any NSObjectProtocol)?
    /// Keeps late answers for an earlier item away.
    @ObservationIgnored private var turn = 0

    init(source: any PhotoSource, files: PhotoFiles) {
        self.source = source
        self.files = files
    }

    // MARK: Which one

    func open(_ index: Int, in list: any PhotoList) {
        guard index >= 0, index < list.count else { return }
        self.list = list
        show(index)
    }

    /// The next or previous one. Nothing happens at either end.
    public func step(_ offset: Int) {
        guard isOpen, let list, (0..<list.count).contains(index + offset) else { return }
        show(index + offset)
    }

    public func close() {
        clear()
        item = nil
        list = nil
    }

    private func show(_ index: Int) {
        guard let list else { return }
        clear()
        self.index = index
        let item = list.item(at: index)
        self.item = item
        let turn = turn
        preview = source.thumbnail(of: item, pixels: 512, shape: .whole) { [weak self] image in
            guard let self, turn == self.turn, picture == nil || isRough else { return }
            (picture, isRough) = (image, true)
        }
        load()
    }

    /// True while `picture` is only a thumbnail.
    public private(set) var isRough = false

    private func clear() {
        turn += 1
        loading?.cancel()
        loading = nil
        preview?.cancel()
        preview = nil
        player?.pause()
        (picture, player, progress, problem) = (nil, nil, nil, nil)
        (askedPixels, isRough) = (0, false)
        forgetMotion()
    }

    private func forgetMotion() {
        endMotion()
        motionLoading?.cancel()
        motionLoading = nil
        if let motionFile { files.remove(motionFile) }
        motionFile = nil
    }

    /// The library changed. The same item stays open, with its new picture if it was edited.
    func update(_ list: any PhotoList) {
        guard let item, self.list != nil else { return }
        self.list = list
        guard let found = list.index(of: item.id) else {
            // It was deleted, or left the album.
            if list.count == 0 { close() } else { show(min(index, list.count - 1)) }
            return
        }
        index = found
        let new = list.item(at: found)
        guard new != item else { return }
        self.item = new
        if !new.isVideo, new.revision != item.revision {
            forgetMotion()
            load(whole: askedPixels == nil)
        }
    }

    // MARK: Loading

    /// The picture is shown larger than fits, so the whole size is needed.
    public func needWholeSize() {
        guard let item, !item.isVideo, let askedPixels, askedPixels < max(item.width, item.height) else { return }
        load(whole: true)
    }

    private func loadMore() {
        guard let item, !item.isVideo, let askedPixels, askedPixels > 0, askedPixels < max(item.width, item.height) else { return }
        load()
    }

    public func retry() {
        guard item != nil else { return }
        load(whole: askedPixels == nil)
    }

    private func load(whole: Bool = false) {
        guard let item else { return }
        loading?.cancel()
        (progress, problem) = (nil, nil)
        let turn = turn, pixels = whole ? nil : spacePixels
        askedPixels = pixels
        let showProgress: PhotoProgress = { [weak self] value in
            guard let self, turn == self.turn, value < 1 else { return }
            progress = value
        }
        loading = Task { [weak self, source] in
            do throws(PhotoError) {
                if item.isVideo {
                    let movie = try await source.movie(of: item, progress: showProgress)
                    guard !Task.isCancelled, let self else { return }
                    let content = AVPlayerItem(asset: movie.asset)
                    content.audioMix = movie.audioMix
                    player = AVPlayer(playerItem: content)
                } else {
                    let image = try await source.picture(of: item, pixels: pixels, progress: showProgress)
                    guard !Task.isCancelled, let self else { return }
                    (picture, isRough) = (image, false)
                }
            } catch {
                guard !Task.isCancelled else { return }
                self?.problem = error.message
            }
            guard !Task.isCancelled, let self else { return }
            progress = nil
        }
    }

    // MARK: Playing

    /// Plays or pauses a video. For a Live Photo it plays the moving part once.
    public func togglePlay() {
        guard let item else { return }
        if item.kind == .livePhoto {
            if wantsMotion { endMotion() } else { playMotion() }
            return
        }
        guard let player else { return }
        if player.rate != 0 {
            player.pause()
        } else {
            if let end = player.currentItem?.duration, end.isNumeric, player.currentTime() >= end { player.seek(to: .zero) }
            player.play()
        }
    }

    /// The panel is no longer on screen.
    func pause() {
        player?.pause()
        endMotion()
    }

    public func playMotion() {
        guard let item, item.kind == .livePhoto, !wantsMotion else { return }
        wantsMotion = true
        if let motionFile { return startMotion(motionFile) }
        guard motionLoading == nil else { return }
        let turn = turn
        motionLoading = Task { [weak self, source, files] in
            var file: URL?
            do {
                let place = try files.place(for: "Live Photo.mov")
                file = place
                try await source.writeMotion(of: item, to: place) { [weak self] value in
                    guard let self, turn == self.turn, value < 1 else { return }
                    progress = value
                }
            } catch {
                if let file { files.remove(file) }
                guard !Task.isCancelled, let self else { return }
                problem = (error as? PhotoError ?? .failed(error.localizedDescription)).message
                (motionLoading, progress, wantsMotion) = (nil, nil, false)
                return
            }
            guard !Task.isCancelled, let self, let file else {
                if let file { files.remove(file) }
                return
            }
            (motionLoading, progress, motionFile) = (nil, nil, file)
            if wantsMotion { startMotion(file) }
        }
    }

    private func startMotion(_ file: URL) {
        let player = AVPlayer(url: file)
        motion = player
        motionEnd = NotificationCenter.default.addObserver(
            forName: AVPlayerItem.didPlayToEndTimeNotification, object: player.currentItem, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.endMotion() }
        }
        player.play()
    }

    /// Back to the still picture.
    public func endMotion() {
        wantsMotion = false
        motion?.pause()
        motion = nil
        motionEnd.map(NotificationCenter.default.removeObserver)
        motionEnd = nil
    }
}
