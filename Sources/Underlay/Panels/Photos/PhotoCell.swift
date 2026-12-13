import AppKit
import UnderlayCore

struct PhotoCellActions {
    var open: () -> Void = {}
    var copy: () -> Void = {}
    var showInPhotos: () -> Void = {}
    var drag: (PhotoCellView, NSEvent, CGImage?) -> Void = { _, _, _ in }
}

final class PhotoCell: NSCollectionViewItem {
    static let identifier = NSUserInterfaceItemIdentifier("photo")
    let photo = PhotoCellView()
    var request: PhotoRequest?

    override func loadView() { view = photo }

    func cancel() {
        request?.cancel()
        request = nil
    }

    override func prepareForReuse() {
        super.prepareForReuse()
        cancel()
        photo.image = nil
    }
}

/// One square of the grid. A click opens it, a drag takes its file along.
final class PhotoCellView: NSView, NSDraggingSource {
    private(set) var item: PhotoItem?
    var actions = PhotoCellActions()
    private let badges = PhotoBadges()
    private var text: PhotoText?
    private var pressed: NSPoint?

    var image: CGImage? { didSet { layer?.contents = image } }
    var isSelected = false { didSet { if isSelected != oldValue { updateColors() } } }

    init() {
        super.init(frame: .zero)
        wantsLayer = true
        layerContentsRedrawPolicy = .never
        layer?.contentsGravity = .resizeAspectFill
        layer?.masksToBounds = true
        badges.autoresizingMask = [.width, .height]
        addSubview(badges)
        setAccessibilityElement(true)
        setAccessibilityRole(.button)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("not used") }

    func show(_ item: PhotoItem, isSelected: Bool, text: PhotoText) {
        (self.item, self.text, self.isSelected) = (item, text, isSelected)
        badges.item = item
        updateColors()
    }

    private func updateColors() {
        effectiveAppearance.performAsCurrentDrawingAppearance {
            layer?.backgroundColor = NSColor.quaternaryLabelColor.cgColor
            layer?.borderColor = NSColor.controlAccentColor.cgColor
        }
        layer?.borderWidth = isSelected ? 4 : 0
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        updateColors()
    }

    // MARK: Mouse

    override func hitTest(_ point: NSPoint) -> NSView? { super.hitTest(point) == nil ? nil : self }
    override func mouseDown(with event: NSEvent) { pressed = event.locationInWindow }

    override func mouseDragged(with event: NSEvent) {
        guard let start = pressed, hypot(event.locationInWindow.x - start.x, event.locationInWindow.y - start.y) > 4 else { return }
        pressed = nil
        actions.drag(self, event, image)
    }

    override func mouseUp(with event: NSEvent) {
        guard pressed != nil else { return }
        pressed = nil
        if bounds.contains(convert(event.locationInWindow, from: nil)) { actions.open() }
    }

    func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation { .copy }

    override func menu(for event: NSEvent) -> NSMenu? {
        let menu = NSMenu()
        for (title, action) in [("Open", #selector(openItem)), ("Copy", #selector(copyItem)), ("Show in Photos", #selector(showItem))] {
            menu.addItem(withTitle: title, action: action, keyEquivalent: "").target = self
        }
        return menu
    }

    @objc private func openItem() { actions.open() }
    @objc private func copyItem() { actions.copy() }
    @objc private func showItem() { actions.showInPhotos() }

    // MARK: VoiceOver

    override func accessibilityLabel() -> String? { item.flatMap { text?.spoken($0) } }
    override func isAccessibilitySelected() -> Bool { isSelected }

    override func accessibilityPerformPress() -> Bool {
        actions.open()
        return true
    }
}

/// The length of a video, and marks for Live Photos and favorites.
private final class PhotoBadges: NSView {
    var item: PhotoItem? { didSet { if item != oldValue { needsDisplay = true } } }

    private static let heart = symbol("heart.fill")
    private static let live = symbol("livephoto")

    private static func symbol(_ name: String) -> NSImage? {
        let style = NSImage.SymbolConfiguration(pointSize: 12, weight: .semibold).applying(.init(paletteColors: [.white]))
        return NSImage(systemSymbolName: name, accessibilityDescription: nil)?.withSymbolConfiguration(style)
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let item, bounds.width >= 50 else { return }
        // White marks stay readable on white pictures.
        let shadow = NSShadow()
        shadow.shadowColor = .black.withAlphaComponent(0.7)
        shadow.shadowBlurRadius = 3
        shadow.set()
        if item.isFavorite { draw(Self.heart) { _ in NSPoint(x: 5, y: 5) } }
        if item.kind == .livePhoto { draw(Self.live) { NSPoint(x: 5, y: self.bounds.height - $0.height - 5) } }
        if case .video(let seconds) = item.kind {
            let length = NSAttributedString(string: PhotoText.length(seconds), attributes: [
                .font: NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .semibold), .foregroundColor: NSColor.white, .shadow: shadow,
            ])
            length.draw(at: NSPoint(x: bounds.width - length.size().width - 5, y: 4))
        }
    }

    private func draw(_ symbol: NSImage?, at place: (NSSize) -> NSPoint) {
        guard let symbol else { return }
        symbol.draw(at: place(symbol.size), from: .zero, operation: .sourceOver, fraction: 1)
    }
}

/// The day or month above its photos.
final class PhotoSectionTitle: NSView {
    static let identifier = NSUserInterfaceItemIdentifier("title")
    private let label = NSTextField(labelWithString: "")

    var text: String {
        get { label.stringValue }
        set { label.stringValue = newValue }
    }

    override init(frame: NSRect) {
        super.init(frame: frame)
        label.font = .systemFont(ofSize: NSFont.systemFontSize, weight: .semibold)
        label.lineBreakMode = .byTruncatingTail
        label.translatesAutoresizingMaskIntoConstraints = false
        addSubview(label)
        NSLayoutConstraint.activate([
            label.leadingAnchor.constraint(equalTo: leadingAnchor),
            label.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor),
            label.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -6),
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("not used") }
}
