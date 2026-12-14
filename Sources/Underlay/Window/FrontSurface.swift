import AppKit
import SwiftUI

/// Front's look for a small window: the blur, the tint with the band along its top, and the content.
@MainActor
final class FrontSurface: NSVisualEffectView {
    init(bandHeight: CGFloat, content: some View) {
        super.init(frame: .zero)
        material = .hudWindow
        blendingMode = .behindWindow
        state = .active
        let backdrop = FrontBackdrop(isFirm: true)
        backdrop.bandHeight = bandHeight
        let hosting = NSHostingView(rootView: content)
        hosting.sizingOptions = []
        for view in [backdrop, hosting] {
            view.frame = bounds
            view.autoresizingMask = [.width, .height]
            addSubview(view)
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }
}
