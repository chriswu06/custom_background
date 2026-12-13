import AVFoundation
import AppKit
import SwiftUI
import UnderlayCore

/// Lets the keys and buttons change the zoom of the photo on screen.
@MainActor @Observable
final class PhotoZoomer {
    fileprivate(set) var isZoomed = false
    fileprivate(set) var isAtLimit = false
    @ObservationIgnored fileprivate weak var view: PhotoScrollView?

    /// False if there is no photo to zoom.
    func zoom(larger: Bool) -> Bool {
        guard let view else { return false }
        view.step(larger: larger)
        return true
    }

    func fit() -> Bool {
        guard let view else { return false }
        view.zoom(to: 1)
        return true
    }
}

/// A photo that can be zoomed and moved. A press on a Live Photo plays it, and a drag takes the file along,
/// or moves the photo if it is zoomed.
struct PhotoZoomView: NSViewRepresentable {
    let model: PhotosModel
    let viewer: PhotoViewer
    let zoomer: PhotoZoomer
    let item: PhotoItem
    let image: CGImage?
    let motion: AVPlayer?
    let spoken: String

    func makeNSView(context: Context) -> PhotoScrollView {
        let view = PhotoScrollView(zoomer: zoomer)
        view.picture.onDrag = { [weak view, weak model] event in
            guard let view, let model, let item = model.viewer.item else { return }
            PhotoDrag.begin(item, model: model, from: view.picture, frame: view.picture.bounds, event: event, image: view.picture.image)
        }
        view.picture.onPress = { [weak viewer] isDown in
            if isDown { viewer?.playMotion() } else { viewer?.endMotion() }
        }
        view.onNeedWholeSize = { [weak viewer] in viewer?.needWholeSize() }
        view.onSpace = { [weak viewer] pixels in viewer?.spacePixels = pixels }
        return view
    }

    func updateNSView(_ view: PhotoScrollView, context: Context) {
        view.show(item, image: image)
        view.picture.motion = motion
        view.picture.setAccessibilityLabel(spoken)
    }
}

final class PhotoScrollView: NSScrollView {
    let picture = PhotoPictureView()
    var onNeedWholeSize: () -> Void = {}
    /// Gets the longer side of the space, in pixels.
    var onSpace: (Int) -> Void = { _ in }

    private let zoomer: PhotoZoomer
    private var item: PhotoItem?
    private var screenScale: Double { Double(window?.backingScaleFactor ?? 2) }

    init(zoomer: PhotoZoomer) {
        self.zoomer = zoomer
        super.init(frame: .zero)
        zoomer.view = self
        contentView = CenteringClipView()
        documentView = picture
        drawsBackground = false
        hasVerticalScroller = true
        hasHorizontalScroller = true
        scrollerStyle = .overlay
        autohidesScrollers = true
        allowsMagnification = true
        minMagnification = 1
        picture.onDoubleClick = { [weak self] in self?.toggleZoom(at: $0) }
        NotificationCenter.default.addObserver(self, selector: #selector(zoomChanged), name: NSView.boundsDidChangeNotification, object: contentView)
        contentView.postsBoundsChangedNotifications = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("not used") }

    func show(_ item: PhotoItem, image: CGImage?) {
        let isOther = item.id != self.item?.id
        let hasOtherShape = item.width != self.item?.width || item.height != self.item?.height
        self.item = item
        picture.image = image
        picture.canPress = item.kind == .livePhoto
        if isOther { magnification = 1 }
        if isOther || hasOtherShape { arrange() }
    }

    override func setFrameSize(_ size: NSSize) {
        let changed = size != frame.size
        super.setFrameSize(size)
        if changed { arrange() }
    }

    /// The photo's own size is the one that fits, so that a zoom of 1 always shows all of it.
    private func arrange() {
        guard let item, frame.width > 0, frame.height > 0 else { return }
        let fit = PhotoZoom.fit(width: item.width, height: item.height, in: frame.size)
        picture.frame = NSRect(origin: .zero, size: fit)
        maxMagnification = PhotoZoom.limit(actualSize: actualSize)
        // In steps, so that not every moment of resizing the window asks for another picture.
        onSpace(Int((max(frame.width, frame.height) * screenScale / 512).rounded(.up)) * 512)
        zoomChanged()
    }

    private var actualSize: Double { PhotoZoom.actualSize(width: item?.width ?? 0, fit: picture.frame.size, screenScale: screenScale) }

    // MARK: Zoom

    func step(larger: Bool) { zoom(to: PhotoZoom.stepped(magnification, larger: larger, limit: maxMagnification)) }

    func zoom(to zoom: Double, at point: NSPoint? = nil) {
        let visible = documentVisibleRect
        let center = point ?? NSPoint(x: visible.midX, y: visible.midY)
        setMagnification(zoom, centeredAt: center)
        zoomChanged()
    }

    private func toggleZoom(at point: NSPoint) { zoom(to: PhotoZoom.toggled(magnification, actualSize: actualSize), at: point) }

    override func smartMagnify(with event: NSEvent) { toggleZoom(at: picture.convert(event.locationInWindow, from: nil)) }

    @objc private func zoomChanged() {
        let isZoomed = magnification > 1.01, isAtLimit = magnification >= maxMagnification - 0.01
        picture.isMovable = isZoomed
        // Only real changes, since this also comes while SwiftUI updates its views.
        guard isZoomed != zoomer.isZoomed || isAtLimit != zoomer.isAtLimit else { return }
        Task { [weak self, zoomer] in
            (zoomer.isZoomed, zoomer.isAtLimit) = (isZoomed, isAtLimit)
            if isZoomed { self?.onNeedWholeSize() }
        }
    }
}

/// Keeps a photo that is smaller than the space in its middle.
private final class CenteringClipView: NSClipView {
    override init(frame: NSRect) {
        super.init(frame: frame)
        drawsBackground = false
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("not used") }

    override func constrainBoundsRect(_ proposed: NSRect) -> NSRect {
        var bounds = super.constrainBoundsRect(proposed)
        guard let document = documentView?.frame else { return bounds }
        if bounds.width > document.width { bounds.origin.x = document.midX - bounds.width / 2 }
        if bounds.height > document.height { bounds.origin.y = document.midY - bounds.height / 2 }
        return bounds
    }
}

final class PhotoPictureView: NSView, NSDraggingSource {
    var onDrag: (NSEvent) -> Void = { _ in }
    var onPress: (Bool) -> Void = { _ in }
    var onDoubleClick: (NSPoint) -> Void = { _ in }
    var canPress = false
    /// True while the photo is larger than the space, when a drag moves it.
    var isMovable = false { didSet { if isMovable != oldValue { window?.invalidateCursorRects(for: self) } } }

    private var start: NSPoint?
    private var holding: Task<Void, Never>?
    private var isPressed = false
    private var motionLayer: AVPlayerLayer?

    init() {
        super.init(frame: .zero)
        wantsLayer = true
        layerContentsRedrawPolicy = .never
        layer?.contentsGravity = .resize
        setAccessibilityElement(true)
        setAccessibilityRole(.image)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("not used") }

    var image: CGImage? { didSet { if image !== oldValue { layer?.contents = image } } }

    /// Plays over the still picture.
    var motion: AVPlayer? {
        didSet {
            guard motion !== oldValue else { return }
            motionLayer?.removeFromSuperlayer()
            motionLayer = motion.map(AVPlayerLayer.init(player:))
            guard let motionLayer else { return }
            motionLayer.frame = bounds
            motionLayer.autoresizingMask = [.layerWidthSizable, .layerHeightSizable]
            motionLayer.videoGravity = .resizeAspectFill
            layer?.addSublayer(motionLayer)
        }
    }

    // MARK: Mouse

    override func mouseDown(with event: NSEvent) {
        guard event.clickCount < 2 else { return onDoubleClick(convert(event.locationInWindow, from: nil)) }
        start = event.locationInWindow
        guard canPress else { return }
        holding = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(250))
            guard !Task.isCancelled, let self else { return }
            isPressed = true
            onPress(true)
        }
    }

    override func mouseDragged(with event: NSEvent) {
        guard let start, !isPressed else { return }
        if isMovable {
            holding?.cancel()
            scroll(x: event.locationInWindow.x - start.x, y: event.locationInWindow.y - start.y)
            self.start = event.locationInWindow
        } else if hypot(event.locationInWindow.x - start.x, event.locationInWindow.y - start.y) > 4 {
            release()
            onDrag(event)
        }
    }

    override func mouseUp(with event: NSEvent) { release() }

    private func release() {
        start = nil
        holding?.cancel()
        holding = nil
        if isPressed { onPress(false) }
        isPressed = false
    }

    private func scroll(x: Double, y: Double) {
        guard let scroll = enclosingScrollView else { return }
        let clip = scroll.contentView, zoom = scroll.magnification
        var bounds = clip.bounds
        bounds.origin.x -= x / zoom
        bounds.origin.y -= y / zoom
        clip.scroll(to: clip.constrainBoundsRect(bounds).origin)
        scroll.reflectScrolledClipView(clip)
    }

    override func resetCursorRects() { if isMovable { addCursorRect(visibleRect, cursor: .openHand) } }

    func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation { .copy }
}
