import CoreGraphics

/// Where FaceTime's own controls are in its window, in points from its top left. Underlay shows the whole picture and covers only these:
/// cutting them off cut off part of the video too.
public struct CallChrome: Equatable, Sendable {
    public var window: CGSize
    /// FaceTime's picture of you and its buttons. Covered by Underlay's own picture from the camera.
    public var selfView: CGRect?
    /// FaceTime's other controls over the picture (its name bar, the button for sharing the screen, the window's buttons), each group of
    /// them as one patch. Covered.
    public var controls: [CGRect]

    public init(window: CGSize, selfView: CGRect?, controls: [CGRect]) {
        self.window = window
        self.selfView = selfView
        self.controls = controls
    }

    /// Controls that are close together become one patch, a little larger than they are, so that no edge or shadow of them shows and the
    /// picture isn't spotted with small ones. Only the window's own part of a patch counts.
    public static func patches(_ controls: [CGRect], in window: CGSize, margin: CGFloat = 6) -> [CGRect] {
        let bounds = CGRect(origin: .zero, size: window)
        var list = controls.filter { !$0.isNull && $0.width > 0 && $0.height > 0 }.map { $0.insetBy(dx: -margin, dy: -margin) }
        var isMerging = true
        while isMerging {
            isMerging = false
            search: for i in list.indices {
                for j in list.indices where j > i && list[i].intersects(list[j]) {
                    list[i] = list[i].union(list[j])
                    list.remove(at: j)
                    isMerging = true
                    break search
                }
            }
        }
        return list.map { $0.intersection(bounds) }.filter { !$0.isNull && $0.width > 0 && $0.height > 0 }
            .sorted { ($0.minY, $0.minX) < ($1.minY, $1.minX) }
    }

    /// The size FaceTime's window should have to fill this space with its shape kept. FaceTime draws the picture, and asks the other side
    /// for it, at the size of its window: a small window blown up to the tab was blurred.
    public static func fit(_ window: CGSize, into space: CGSize) -> CGSize {
        guard window.width > 0, window.height > 0, space.width > 0, space.height > 0 else { return window }
        let scale = min(space.width / window.width, space.height / window.height)
        return CGSize(width: (window.width * scale).rounded(.down), height: (window.height * scale).rounded(.down))
    }

    /// Whether a window of this size is far enough from the wanted one to be resized. FaceTime keeps its own shape and steps, so a few
    /// points off is as good as it gets.
    public static func needsResizing(_ window: CGSize, to wanted: CGSize) -> Bool {
        abs(window.width - wanted.width) > 12 && abs(window.height - wanted.height) > 12
    }
}
