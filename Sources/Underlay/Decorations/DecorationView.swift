import AppKit
import UnderlayCore

/// A scene of the season: the small one on top of the panel tabs, or the one along the bottom edge. It only looks nice: it takes no clicks and VoiceOver doesn't
/// know it. While it isn't shown it draws nothing and no timer runs.
@MainActor
final class DecorationView: NSView {
    /// How much lower the panels start to make room for it, and how much higher they end.
    static let stripHeight: CGFloat = 14
    static let floorHeight: CGFloat = 28
    /// Pieces may fall on behind the tabs.
    static let height = stripHeight + PanelMetrics.headerHeight

    private let kind: SeasonScenery
    private var pause: Double { 1 / kind.picturesPerSecond }
    /// Things lie or stand only on this much at the right end, where the tabs are. Nil: everywhere.
    var standWidth: CGFloat? { didSet { if standWidth != oldValue { needsDisplay = true } } }

    var choice: Decorations { didSet { if choice != oldValue { update() } } }
    /// Set by the host: the tabs are on screen.
    var isShown = false { didSet { if isShown != oldValue { update() } } }

    private var season: Season?
    /// Seconds the scene has been moving.
    private var elapsed = 0.0
    private var timer: Timer?
    private var isDisplayAsleep = false
    private var canvas: (CGContext, SeasonPalette)?

    init(choice: Decorations, kind: SeasonScenery = .tabs) {
        self.choice = choice
        self.kind = kind
        super.init(frame: .zero)
        wantsLayer = true
        isHidden = true
        let workspace = NSWorkspace.shared.notificationCenter
        workspace.addObserver(self, selector: #selector(displaySlept), name: NSWorkspace.screensDidSleepNotification, object: nil)
        workspace.addObserver(self, selector: #selector(displayWoke), name: NSWorkspace.screensDidWakeNotification, object: nil)
        workspace.addObserver(self, selector: #selector(surroundingsChanged),
                              name: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, object: nil)
        // These can come from another thread.
        for name in [.NSProcessInfoPowerStateDidChange, .NSCalendarDayChanged, NSLocale.currentLocaleDidChangeNotification] as [Notification.Name] {
            NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.update() }
            }
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override var isFlipped: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    @objc private func displaySlept() { isDisplayAsleep = true; update() }
    @objc private func displayWoke() { isDisplayAsleep = false; update() }
    @objc private func surroundingsChanged() { update() }

    static var isStill: Bool {
        NSWorkspace.shared.accessibilityDisplayShouldReduceMotion || ProcessInfo.processInfo.isLowPowerModeEnabled
    }

    private func update() {
        let now = choice.current
        if now != season { (season, elapsed) = (now, 0) }
        let isVisible = isShown && season != nil
        isHidden = !isVisible
        needsDisplay = isVisible
        let moves = isVisible && !isDisplayAsleep && !Self.isStill
        guard moves != (timer != nil) else { return }
        timer?.invalidate()
        timer = nil
        guard moves else { return }
        let timer = Timer(timeInterval: pause, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.step() }
        }
        timer.tolerance = 0.2 * pause
        // Also while a menu is open or the window is dragged.
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    /// In winter nothing on the ground moves, except now and then a snowball.
    private var moves: Bool {
        guard kind == .floor, season == .winter else { return true }
        return SeasonScene(width: bounds.width / kind.zoom, height: bounds.height / kind.zoom).roll(radius: 1.5...5, at: elapsed) != nil
    }

    private func step() {
        let wasMoving = moves
        elapsed += pause
        if wasMoving || moves { needsDisplay = true }
    }

    // `draw` would set up the graphics processor for each of these small pictures. A bitmap in the display's own format
    // needs no conversion either; together that is a few times less work.
    override var wantsUpdateLayer: Bool { true }

    override func updateLayer() {
        let scale = window?.backingScaleFactor ?? 2
        guard let season, let layer, let (context, palette) = canvas(scale: scale) else { return }
        context.clear(CGRect(x: 0, y: 0, width: context.width, height: context.height))
        context.saveGState()
        context.translateBy(x: 0, y: CGFloat(context.height))
        context.scaleBy(x: scale * kind.zoom, y: -scale * kind.zoom)
        let isDark = effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
        let size = CGSize(width: bounds.width / kind.zoom, height: bounds.height / kind.zoom)
        SeasonArtist(context: context, palette: palette, size: size, time: Self.isStill ? SeasonScene.still : elapsed, isDark: isDark,
                     isEvening: Season.isEvening(.now, calendar: .current), kind: kind, standFrom: standWidth.map { max(0, bounds.width - $0) } ?? 0).draw(season)
        context.restoreGState()
        layer.contentsScale = scale
        layer.contents = context.makeImage()
    }

    /// The same one until the size or the display changes.
    private func canvas(scale: CGFloat) -> (CGContext, SeasonPalette)? {
        let width = Int(bounds.width * scale), height = Int(bounds.height * scale)
        guard width > 0, height > 0 else { return nil }
        let space = window?.colorSpace?.cgColorSpace ?? CGColorSpace(name: CGColorSpace.sRGB)!
        if let canvas, canvas.0.width == width, canvas.0.height == height, canvas.1.space == space { return canvas }
        let format = CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
        canvas = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: space, bitmapInfo: format)
            .map { ($0, SeasonPalette(space: space)) }
        return canvas
    }

    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        needsDisplay = true
    }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        needsDisplay = true
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        needsDisplay = true
    }
}

extension Decorations {
    /// The season to show right now, here.
    @MainActor var current: Season? {
        season(on: .now, calendar: .current, isSouthern: Season.isSouthern(region: Locale.current.region?.identifier))
    }
}
