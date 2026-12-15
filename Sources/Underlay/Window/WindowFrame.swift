import AppKit
import UnderlayCore

/// The window's content: the glass, and above its top edge the small things of the season. While they are shown the glass starts
/// a few points lower, so they rest on it instead of being cut off by the edge of the screen or of the window.
@MainActor
final class WindowFrame: NSView {
    let glass: NSView
    private let rim = WindowRimView()

    init(glass: NSView) {
        self.glass = glass
        super.init(frame: .zero)
        addSubview(glass)
        addSubview(rim)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    /// The season to show on the edge; nil for none.
    var season: Season? {
        get { rim.season }
        set {
            guard newValue != rim.season else { return }
            rim.season = newValue
            needsLayout = true
        }
    }

    override func layout() {
        super.layout()
        let room = rim.season == nil ? 0 : CGFloat(WindowRim.rise)
        glass.frame = CGRect(x: 0, y: 0, width: bounds.width, height: max(0, bounds.height - room))
        rim.frame = CGRect(x: 0, y: bounds.height - WindowRimView.height, width: bounds.width, height: WindowRimView.height)
    }
}
