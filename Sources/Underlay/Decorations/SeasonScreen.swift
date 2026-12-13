import AppKit
import UnderlayCore

/// The season on the whole screen, below the overlay: in the free space around it, and faintly through it. Clicks go
/// through to whatever is there. The controller shows it only while Underlay is being used in Front, so it is never over
/// another app that has the keyboard.
@MainActor
final class SeasonScreen {
    private static let floorHeight: CGFloat = 46
    private static let skyHeight: CGFloat = 40

    private let window = NSWindow(contentRect: .zero, styleMask: .borderless, backing: .buffered, defer: false)
    private let falling = FallingView(density: 120)
    private let sky: DecorationView
    private let floor: DecorationView
    private var isShown = false

    init() {
        sky = DecorationView(choice: .off, kind: .sky)
        floor = DecorationView(choice: .off, kind: .floor)
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = false
        window.ignoresMouseEvents = true
        window.isReleasedWhenClosed = false
        window.animationBehavior = .none
        window.level = .init(rawValue: NSWindow.Level.floating.rawValue - 1)
        window.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        window.setAccessibilityElement(false)
        let content = NSView()
        content.setAccessibilityHidden(true)
        [falling, sky, floor].forEach(content.addSubview)
        window.contentView = content
    }

    /// `area` is the screen without its menu bar and Dock.
    func show(_ choice: Decorations, in area: CGRect) {
        window.setFrame(area, display: false)
        let bounds = CGRect(origin: .zero, size: area.size)
        falling.frame = bounds
        floor.frame = CGRect(x: 0, y: 0, width: bounds.width, height: Self.floorHeight)
        sky.frame = CGRect(x: 0, y: bounds.height - Self.skyHeight, width: bounds.width, height: Self.skyHeight)
        for view in [sky, floor] {
            view.choice = choice
            view.isShown = true
        }
        falling.season = DecorationView.isStill ? nil : choice.current
        guard !isShown else { return }
        isShown = true
        window.alphaValue = 0
        window.orderFront(nil)
        fade(to: 1)
    }

    func hide() {
        guard isShown else { return }
        isShown = false
        fade(to: 0)
    }

    private func fade(to alpha: CGFloat) {
        NSAnimationContext.runAnimationGroup { animation in
            animation.duration = 0.35
            window.animator().alphaValue = alpha
        } completionHandler: { [weak self] in
            MainActor.assumeIsolated {
                guard let self, !self.isShown else { return }
                self.window.orderOut(nil)
                self.falling.season = nil
                self.sky.isShown = false
                self.floor.isShown = false
            }
        }
    }
}

extension Decorations {
    /// The season to show right now, here.
    @MainActor var current: Season? {
        season(on: .now, calendar: .current, isSouthern: Season.isSouthern(region: Locale.current.region?.identifier))
    }
}
