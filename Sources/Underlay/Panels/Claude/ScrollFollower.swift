import AppKit
import SwiftUI

/// In the background of a scroll view's content: keeps the end in view while the content grows, until the
/// user scrolls up, and again once they are back at the end.
struct ScrollFollower: NSViewRepresentable {
    /// A new value goes back to the end.
    let restart: Int?

    func makeNSView(context: Context) -> FollowerView { FollowerView() }

    func updateNSView(_ view: FollowerView, context: Context) {
        guard view.restart != restart else { return }
        view.restart = restart
        view.isFollowing = true
        view.scrollToEnd()
    }

    final class FollowerView: NSView {
        var restart: Int?
        var isFollowing = true
        private var isScrolling = false
        private var lastSize = CGSize.zero

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            NotificationCenter.default.removeObserver(self)
            guard window != nil, let clip = enclosingScrollView?.contentView, let document = clip.documentView else { return }
            clip.postsBoundsChangedNotifications = true
            document.postsFrameChangedNotifications = true
            let center = NotificationCenter.default
            center.addObserver(self, selector: #selector(scrolled), name: NSView.boundsDidChangeNotification, object: clip)
            center.addObserver(self, selector: #selector(grown), name: NSView.frameDidChangeNotification, object: document)
            scrollToEnd()
        }

        @objc private func scrolled() {
            guard !isScrolling, let clip = enclosingScrollView?.contentView else { return }
            if clip.bounds.size != lastSize {
                // The window changed, not the user's place.
                lastSize = clip.bounds.size
                if isFollowing { scrollToEnd() }
            } else {
                isFollowing = end(of: clip) - clip.bounds.minY < 24
            }
        }

        @objc private func grown() { if isFollowing { scrollToEnd() } }

        func scrollToEnd() {
            guard let scroll = enclosingScrollView else { return }
            let clip = scroll.contentView
            lastSize = clip.bounds.size
            isScrolling = true
            clip.scroll(to: CGPoint(x: clip.bounds.minX, y: end(of: clip)))
            scroll.reflectScrolledClipView(clip)
            isScrolling = false
        }

        private func end(of clip: NSClipView) -> CGFloat {
            max((clip.documentView?.frame.height ?? 0) - clip.bounds.height + clip.contentInsets.bottom, -clip.contentInsets.top)
        }
    }
}
