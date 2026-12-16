import AppKit
import os
import RiveRuntime
import UnderlayCore

/// Clay at the foot of the window. He plays the Rive file when there is one (`ClayRive`), and is a still picture otherwise (for now
/// the plain stand-in of `ClayArt`), or as glass, which is the window's own glass in his shape. Like the decorations he takes no clicks and VoiceOver doesn't know him;
/// he only notices the pointer passing over him. With Reduce Motion or in Low Power Mode he keeps still, and while he isn't on
/// screen nothing of his runs.
@MainActor
final class ClayView: NSView {
    enum Place { case front, desktop }
    /// For the animator: Console.app, category "clay", says which file plays and which of the properties it has.
    nonisolated static let log = Logger(subsystem: "local.underlay.Underlay", category: "clay")

    var style: ClayStyle { didSet { if style != oldValue { update() } } }
    /// Whether a file in Clay's folder is played. Off: the folder isn't watched or read.
    var usesFolder: Bool { didSet { if usesFolder != oldValue { watchDropFolder(); loadRive() } } }
    var decorations: Decorations { didSet { if decorations != oldValue { seasonChanged() } } }
    /// Where the window is; nil while it is invisible.
    var place: Place? { didSet { if place != oldValue { update() } } }
    /// The glass's lights, as in `GlassPalette`.
    var lights: [NSColor] = GlassPalette.today.lights { didSet { if lights != oldValue { glassLayers = nil; update() } } }

    private var season: Season
    private let stillView = NSImageView()
    private let glass = NSVisualEffectView()
    private let glassFace = NSImageView()
    private var glassLayers: ClayGlass.Layers?
    private var rive: LoadedRive?
    private var riveView: RiveUIView?
    private var loading: Task<Void, Never>?
    private var director = ClayDirector()
    private var blinkTimer: Timer?
    private var idleTimer: Timer?
    private var dozeTimer: Timer?
    private var hiddenSince: Date? = .distantPast
    private var watches: [DispatchSourceFileSystemObject] = []
    private var isDisplayAsleep = false
    private var isHovered = false

    init(style: ClayStyle, decorations: Decorations, usesFolder: Bool) {
        self.style = style
        self.usesFolder = usesFolder
        self.decorations = decorations
        season = ClayArt.season(decorations)
        super.init(frame: .zero)
        wantsLayer = true
        isHidden = true
        for view in [stillView, glassFace] { view.imageScaling = .scaleProportionallyUpOrDown; view.imageAlignment = .alignBottom }
        glass.material = .hudWindow
        // The window is glass over the desktop already: Clay is glass over what is in the window.
        glass.blendingMode = .withinWindow
        glass.state = .active
        // Mostly clear: what is behind him shows through, only a little frosted.
        glass.alphaValue = ClayGlass.frost
        for view in [stillView, glass, glassFace] as [NSView] {
            view.frame = bounds
            view.autoresizingMask = [.width, .height]
            view.isHidden = true
            addSubview(view)
        }
        let workspace = NSWorkspace.shared.notificationCenter
        workspace.addObserver(self, selector: #selector(displaySlept), name: NSWorkspace.screensDidSleepNotification, object: nil)
        workspace.addObserver(self, selector: #selector(displayWoke), name: NSWorkspace.screensDidWakeNotification, object: nil)
        workspace.addObserver(self, selector: #selector(surroundingsChanged), name: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, object: nil)
        for name in [.NSProcessInfoPowerStateDidChange, NSLocale.currentLocaleDidChangeNotification] as [Notification.Name] {
            NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.update() }
            }
        }
        NotificationCenter.default.addObserver(forName: .NSCalendarDayChanged, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.seasonChanged() }
        }
        RiveLog.logger = ClayRiveLogger()
        watchDropFolder()
        loadRive()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }
    override func isAccessibilityElement() -> Bool { false }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
    }

    override func mouseEntered(with event: NSEvent) { hover(true) }
    override func mouseExited(with event: NSEvent) { hover(false) }

    override func layout() {
        super.layout()
        // The glass is cut to Clay at the size he is drawn.
        if let mask = glassLayers?.mask, mask.size != bounds.size, bounds.width > 0 { glass.maskImage = resized(mask) }
    }

    @objc private func displaySlept() { isDisplayAsleep = true; update() }
    @objc private func displayWoke() { isDisplayAsleep = false; update() }
    @objc private func surroundingsChanged() { update() }

    // MARK: Showing

    private func seasonChanged() {
        let now = ClayArt.season(decorations)
        guard now != season else { return }
        season = now
        glassLayers = nil
        rive?.setSeason(now)
        update()
    }

    private func update() {
        let isGlass = place.flatMap { style.isGlass(inFront: $0 == .front) }
        let wasHidden = isHidden
        guard let isGlass else {
            if !isHidden { hiddenSince = .now }
            isHidden = true
            riveView?.isPaused = true
            stopTimers()
            return
        }
        isHidden = false
        let moves = !DecorationView.isStill && !isDisplayAsleep
        // Glass needs a Rive file that knows how; otherwise he is glass but still.
        let plays = moves && rive != nil && (!isGlass || rive?.hasGlass == true)
        if rive != nil { explain(plays: plays, moves: moves, isGlass: isGlass) }
        rive?.set(ClayRive.Property.glass, isGlass)
        riveView?.isHidden = !plays
        riveView?.isPaused = !plays
        stillView.isHidden = plays || isGlass
        glass.isHidden = plays || !isGlass
        glassFace.isHidden = glass.isHidden
        if !stillView.isHidden { stillView.image = NSImage(cgImage: ClayArt.picture(season), size: .zero) }
        if !glass.isHidden { showGlass() }
        if plays {
            if dozeTimer == nil { startTimers() }
            if wasHidden, let since = hiddenSince, let greeting = ClayDirector.greeting(afterAway: Date.now.timeIntervalSince(since)) {
                rive?.fire(greeting.rawValue)
            }
        } else {
            stopTimers()
        }
        hiddenSince = nil
    }

    private var lastReason: String?

    /// Says once in Clay's log why a file that loaded isn't playing, so that a file that seems to show nothing has an answer.
    private func explain(plays: Bool, moves: Bool, isGlass: Bool) {
        let reason: String? = if plays { nil }
            else if isDisplayAsleep { "the display is asleep" }
            else if !moves { "Reduce Motion or Low Power Mode is on, so Clay keeps still and shows his picture" }
            else if isGlass { "Underlay is in Translucent and the file has no boolean \(ClayRive.Property.glass) in its view model Clay, so the glass picture shows; Front plays the file" }
            else { nil }
        guard reason != lastReason else { return }
        lastReason = reason
        if let reason { Self.log.notice("Clay's Rive file isn't playing: \(reason, privacy: .public).") }
        else { Self.log.notice("Clay's Rive file is playing.") }
    }

    private func showGlass() {
        if glassLayers == nil {
            let still = ClayArt.picture(season)
            glassLayers = ClayGlass.layers(from: still, lights: lights, size: NSSize(width: still.width, height: still.height))
        }
        guard let glassLayers else { return }
        glass.maskImage = resized(glassLayers.mask)
        glassFace.image = glassLayers.overlay
    }

    /// The same picture, at the view's size, for the glass's mask, which is stretched and not fitted.
    private func resized(_ image: NSImage) -> NSImage {
        let size = bounds.size
        return NSImage(size: size, flipped: false) { rect in image.draw(in: rect); return true }
    }

    // MARK: Life

    private func startTimers() {
        scheduleBlink()
        scheduleIdle()
        // Whether the Mac has been left alone. Reading the time since the last input needs no permission.
        dozeTimer = run(Timer(timeInterval: 20, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.checkDozing() } })
        checkDozing()
    }

    private func stopTimers() {
        for timer in [blinkTimer, idleTimer, dozeTimer] { timer?.invalidate() }
        (blinkTimer, idleTimer, dozeTimer) = (nil, nil, nil)
    }

    private func run(_ timer: Timer) -> Timer {
        timer.tolerance = 0.3
        // Also while a menu is open or the window is dragged.
        RunLoop.main.add(timer, forMode: .common)
        return timer
    }

    private var isDozing = false

    private func checkDozing() {
        let idle = CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: CGEventType(rawValue: ~0)!)
        let dozing = ClayDirector.isDozing(secondsSinceInput: idle)
        guard dozing != isDozing else { return }
        isDozing = dozing
        rive?.set(ClayRive.Property.dozing, dozing)
    }

    private func scheduleBlink() {
        let blink = director.nextBlink()
        blinkTimer = run(Timer(timeInterval: blink.after, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.blinkTimer != nil else { return }
                if !self.isDozing {
                    self.rive?.fire(ClayRive.Property.blink)
                    if blink.isDouble {
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.32) { [weak self] in self?.rive?.fire(ClayRive.Property.blink) }
                    }
                }
                self.scheduleBlink()
            }
        })
    }

    private func scheduleIdle() {
        idleTimer = run(Timer(timeInterval: director.nextIdleGap(), repeats: false) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.idleTimer != nil else { return }
                // Not while the pointer is on him: he is looking back.
                if !self.isDozing, !self.isHovered { self.rive?.fire(self.director.pickIdle(at: .now, calendar: .current).rawValue) }
                self.scheduleIdle()
            }
        })
    }

    private func hover(_ isOver: Bool) {
        isHovered = isOver
        rive?.set(ClayRive.Property.hover, isOver)
    }

    // MARK: The Rive file

    /// Reads the file again when one is dropped in, replaced or taken away.
    private func watchDropFolder() {
        watches.forEach { $0.cancel() }
        watches = []
        guard usesFolder else { return }
        let folder = ClayRive.dropFolder
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let file = folder.appending(path: ClayRive.fileName)
        for url in [folder, file] {
            let descriptor = open(url.path(percentEncoded: false), O_EVTONLY)
            guard descriptor >= 0 else { continue }
            let source = DispatchSource.makeFileSystemObjectSource(fileDescriptor: descriptor, eventMask: [.write, .delete, .rename, .extend], queue: .main)
            source.setEventHandler { [weak self] in
                MainActor.assumeIsolated {
                    // A save comes in several steps: read it when they are over.
                    self?.reloadSoon?.cancel()
                    let work = DispatchWorkItem { [weak self] in self?.watchDropFolder(); self?.loadRive() }
                    self?.reloadSoon = work
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.6, execute: work)
                }
            }
            source.setCancelHandler { close(descriptor) }
            source.resume()
            watches.append(source)
        }
    }

    private var reloadSoon: DispatchWorkItem?

    private func loadRive() {
        loading?.cancel()
        guard let url = ClayRive.file(in: usesFolder ? ClayRive.dropFolder : nil, bundled: ClayArt.bundledRive) else { show(nil); return }
        let season = season
        // Which file, without the path: it has the user's name in it.
        let which = url == ClayArt.bundledRive ? "the \(ClayRive.fileName) inside Underlay" : "the \(ClayRive.fileName) in Clay's folder"
        loading = Task { [weak self] in
            do {
                let loaded = try await LoadedRive.load(url, season: season)
                guard !Task.isCancelled else { return }
                Self.log.notice("Clay plays \(which, privacy: .public). \(loaded.report, privacy: .public)")
                self?.show(loaded)
            } catch {
                guard !Task.isCancelled else { return }
                Self.log.error("Clay can't play \(which, privacy: .public): \(error.localizedDescription, privacy: .public)")
                self?.show(nil)
            }
        }
    }

    private func show(_ loaded: LoadedRive?) {
        riveView?.removeFromSuperview()
        riveView = nil
        rive = loaded
        lastReason = "a new file"
        if let loaded {
            let view = RiveUIView(rive: loaded.rive, delegate: self, isPaused: true)
            view.isOpaque = false
            // Gentle motion doesn't need more, and the battery is glad of it.
            view.frameRate = .fps(30)
            view.frame = bounds
            view.autoresizingMask = [.width, .height]
            addSubview(view, positioned: .below, relativeTo: stillView)
            riveView = view
            loaded.set(ClayRive.Property.hover, isHovered)
            loaded.set(ClayRive.Property.dozing, isDozing)
        }
        stopTimers()
        update()
    }
}

/// Rive's runtime says nothing unless it is given a logger: without one, a file that loads but can't be drawn fails silently.
/// Its messages go to Clay's log, readable (unlike Rive's own system logger, whose messages are private).
private struct ClayRiveLogger: RiveLog.Logger {
    func notice(tag: RiveLog.Tag, _ message: @escaping () -> String) {}
    func debug(tag: RiveLog.Tag, _ message: @escaping () -> String) {
        ClayView.log.debug("Rive \(String(describing: tag), privacy: .public): \(message(), privacy: .public)")
    }
    func trace(tag: RiveLog.Tag, _ message: @escaping () -> String) {}
    func info(tag: RiveLog.Tag, _ message: @escaping () -> String) {}
    func error(tag: RiveLog.Tag, error: (any Error)?, _ message: @escaping () -> String) {
        ClayView.log.error("Rive \(String(describing: tag), privacy: .public): \(message(), privacy: .public)\(error.map { " (\($0.localizedDescription))" } ?? "", privacy: .public)")
    }
    func warning(tag: RiveLog.Tag, _ message: @escaping () -> String) {
        ClayView.log.warning("Rive \(String(describing: tag), privacy: .public): \(message(), privacy: .public)")
    }
    func fault(tag: RiveLog.Tag, _ message: @escaping () -> String) {
        ClayView.log.fault("Rive \(String(describing: tag), privacy: .public): \(message(), privacy: .public)")
    }
    func critical(tag: RiveLog.Tag, _ message: @escaping () -> String) {
        ClayView.log.critical("Rive \(String(describing: tag), privacy: .public): \(message(), privacy: .public)")
    }
}

private enum ClayFileError: LocalizedError {
    case noStateMachine
    case refused(String)
    var errorDescription: String? {
        switch self {
        case .noStateMachine: "its artboard has no state machine; Underlay plays the one named Clay."
        case .refused(let why): why
        }
    }
}

extension ClayView: RiveUIViewDelegate {
    func view(_ view: RiveUIView, didReceiveError error: RiveUIViewError) {
        Self.log.error("Clay can't be drawn: \(error.localizedDescription, privacy: .public)")
    }
}

/// A Rive file that is ready to play, with the properties of its view model `Clay`.
@MainActor
private final class LoadedRive {
    let rive: Rive
    private let instance: ViewModelInstance?
    private let properties: [String: ViewModelProperty.DataType]
    var hasGlass: Bool { properties[ClayRive.Property.glass] == .boolean }
    /// What Underlay found of what it uses, and what it didn't.
    let report: String

    private init(rive: Rive, instance: ViewModelInstance?, properties: [String: ViewModelProperty.DataType], report: String) {
        self.rive = rive
        self.instance = instance
        self.properties = properties
        self.report = report
    }

    private static var worker: Worker?

    static func load(_ url: URL, season: Season) async throws -> LoadedRive {
        let facts = try url.resourceValues(forKeys: [.isSymbolicLinkKey, .fileSizeKey])
        if let why = ClayRive.refusal(isLink: facts.isSymbolicLink == true, size: facts.fileSize ?? 0) { throw ClayFileError.refused(why) }
        let data = try Data(contentsOf: url)
        let worker: Worker
        if let shared = Self.worker { worker = shared } else { worker = try await Worker(); Self.worker = worker }
        let file = try await File(source: .data(data), worker: worker)
        let artboards = try await file.getArtboardNames()
        let artboard = try await file.createArtboard(artboards.contains(ClayRive.artboard) ? ClayRive.artboard : nil)
        var instance: ViewModelInstance?
        var properties: [String: ViewModelProperty.DataType] = [:]
        if try await file.getViewModelNames().contains(ClayRive.viewModel) {
            instance = try await file.createViewModelInstance(.viewModelDefault(from: .name(ClayRive.viewModel)))
            for property in try await file.getProperties(of: ClayRive.viewModel) { properties[property.name] = property.type }
        }
        let machines = try await artboard.getStateMachineNames()
        guard !machines.isEmpty else { throw ClayFileError.noStateMachine }
        let machine = try await artboard.createStateMachine(machines.contains(ClayRive.stateMachine) ? ClayRive.stateMachine : nil, binding: instance)
        let rive = try await Rive(file: file, artboard: artboard, stateMachine: machine, fit: .contain(alignment: .bottomCenter))
        var notes = [artboards.contains(ClayRive.artboard) ? "Artboard Clay" : "No artboard Clay, so the first one",
                     machines.contains(ClayRive.stateMachine) ? "state machine Clay" : "no state machine Clay, so the first one"]
        if instance == nil {
            notes.append("no view model Clay, so nothing reacts to Underlay")
        } else {
            let wanted: [(String, [ViewModelProperty.DataType])] = [(ClayRive.Property.season, [.enum, .number, .integer]),
                (ClayRive.Property.glass, [.boolean]), (ClayRive.Property.dozing, [.boolean]), (ClayRive.Property.hover, [.boolean])]
                + ClayRive.Property.triggers.map { ($0, [.trigger]) }
            let found = wanted.filter { properties[$0.0].map($0.1.contains) ?? false }.map(\.0)
            let missing = wanted.map(\.0).filter { !found.contains($0) }
            notes.append("view model Clay with " + (found.isEmpty ? "none" : found.joined(separator: ", "))
                + (missing.isEmpty ? "" : "; missing or of another type: " + missing.joined(separator: ", ")))
        }
        let loaded = LoadedRive(rive: rive, instance: instance, properties: properties, report: notes.joined(separator: "; ") + ".")
        loaded.setSeason(season)
        return loaded
    }

    func setSeason(_ season: Season) {
        let name = ClayRive.Property.season
        switch properties[name] {
        case .enum: instance?.setValue(of: EnumProperty(path: name), to: ClayRive.name(for: season))
        case .number, .integer: instance?.setValue(of: NumberProperty(path: name), to: Float(ClayRive.number(for: season)))
        default: break
        }
    }

    func set(_ name: String, _ value: Bool) {
        guard properties[name] == .boolean else { return }
        instance?.setValue(of: BoolProperty(path: name), to: value)
    }

    func fire(_ name: String) {
        guard properties[name] == .trigger else { return }
        instance?.fire(trigger: TriggerProperty(path: name))
    }
}
