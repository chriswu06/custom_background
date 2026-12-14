import AppKit
import SwiftUI

/// Front's look for a small window: the blur, the tint with the band along its top, and the content.
@MainActor
final class FrontSurface: NSVisualEffectView {
    /// With a `radius` it rounds its own corners and gets Front's outline, for a window without a title bar.
    init(bandHeight: CGFloat, radius: CGFloat? = nil, content: some View) {
        super.init(frame: .zero)
        material = .hudWindow
        blendingMode = .behindWindow
        state = .active
        let backdrop = FrontBackdrop(isFirm: true)
        backdrop.bandHeight = bandHeight
        let hosting = NSHostingView(rootView: content)
        hosting.sizingOptions = []
        var layers: [NSView] = [backdrop, hosting]
        if let radius {
            wantsLayer = true
            layer?.cornerRadius = radius
            layer?.masksToBounds = true
            layers.append(FrontEdge(radius: radius))
        }
        for view in layers {
            view.frame = bounds
            view.autoresizingMask = [.width, .height]
            addSubview(view)
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }
}
