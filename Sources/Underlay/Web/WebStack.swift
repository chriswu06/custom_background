import AppKit
import WebKit

/// A tab's page, with the windows it opens lying over it inside the tab, never as windows of their own above Underlay.
/// Each has a bar that says whose page it is, and a button that closes it.
@MainActor
final class WebStack: NSView {
    let main: WKWebView
    /// The user closed one of them.
    var onClose: (WKWebView) -> Void = { _ in }
    private var layers: [PopUpLayer] = []

    init(main: WKWebView) {
        self.main = main
        super.init(frame: main.frame)
        main.frame = bounds
        main.autoresizingMask = [.width, .height]
        addSubview(main)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    /// What has the keyboard: the window on top, or else the page.
    var front: WKWebView { layers.last { !$0.isHidden }?.page ?? main }

    /// Loads out of sight until `show`, as most such windows are sent somewhere else first.
    func add(_ page: WKWebView) {
        let layer = PopUpLayer(page: page, frame: bounds)
        layer.isHidden = true
        layer.onClose = { [weak self] in self?.onClose(page) }
        layers.append(layer)
        addSubview(layer)
    }

    func contains(_ page: WKWebView) -> Bool { layer(of: page) != nil }
    func isShown(_ page: WKWebView) -> Bool { layer(of: page)?.isHidden == false }

    func show(_ page: WKWebView, title: String) {
        guard let layer = layer(of: page) else { return }
        layer.title = title
        guard layer.isHidden else { return }
        layer.isHidden = false
        // Only while the user is in this tab: a page that loads in the background takes nobody's keyboard.
        if let window, window.isKeyWindow, !isHiddenOrHasHiddenAncestor { window.makeFirstResponder(page) }
    }

    func remove(_ page: WKWebView) {
        guard let layer = layer(of: page) else { return }
        let hadKeyboard = (window?.firstResponder as? NSView)?.isDescendant(of: layer) == true
        layers.removeAll { $0 === layer }
        layer.removeFromSuperview()
        if hadKeyboard { window?.makeFirstResponder(front) }
    }

    func removeAll() { layers.map(\.page).forEach(remove) }

    private func layer(of page: WKWebView) -> PopUpLayer? { layers.first { $0.page === page } }
}

/// A window of a page, inside the tab.
@MainActor
private final class PopUpLayer: NSView {
    let page: WKWebView
    var onClose: () -> Void = {}
    var title: String {
        get { label.stringValue }
        set {
            label.stringValue = newValue
            close.setAccessibilityLabel("Close \(newValue)")
            setAccessibilityLabel(newValue)
        }
    }

    private static let barHeight: CGFloat = 36
    private let bar = NSVisualEffectView()
    private let label = NSTextField(labelWithString: "")
    private let close = NSButton()

    init(page: WKWebView, frame: CGRect) {
        self.page = page
        super.init(frame: frame)
        autoresizingMask = [.width, .height]
        setAccessibilityElement(true)
        setAccessibilityRole(.group)

        bar.material = .headerView
        bar.blendingMode = .withinWindow
        bar.frame = CGRect(x: 0, y: frame.height - Self.barHeight, width: frame.width, height: Self.barHeight)
        bar.autoresizingMask = [.width, .minYMargin]
        addSubview(bar)

        let lock = NSImageView(image: NSImage(systemSymbolName: "lock.fill", accessibilityDescription: nil) ?? NSImage())
        lock.contentTintColor = .secondaryLabelColor
        lock.symbolConfiguration = .init(pointSize: 11, weight: .semibold)
        label.font = .systemFont(ofSize: 13, weight: .semibold)
        label.lineBreakMode = .byTruncatingMiddle
        label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        close.title = "Close"
        close.bezelStyle = .push
        close.controlSize = .small
        close.target = self
        close.action = #selector(closeClicked)
        close.toolTip = "Close this window and return to the tab"
        let row = NSStackView(views: [lock, label, NSView(), close])
        row.spacing = 7
        row.edgeInsets = NSEdgeInsets(top: 0, left: 12, bottom: 0, right: 10)
        row.frame = bar.bounds
        row.autoresizingMask = [.width, .height]
        bar.addSubview(row)

        let line = NSBox()
        line.boxType = .separator
        line.frame = CGRect(x: 0, y: 0, width: frame.width, height: 1)
        line.autoresizingMask = [.width]
        bar.addSubview(line)

        page.frame = CGRect(x: 0, y: 0, width: frame.width, height: max(frame.height - Self.barHeight, 0))
        page.autoresizingMask = [.width, .height]
        addSubview(page)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    @objc private func closeClicked() { onClose() }
}
