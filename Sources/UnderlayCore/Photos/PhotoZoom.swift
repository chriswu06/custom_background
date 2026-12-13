import CoreGraphics

/// How large a photo is shown. A zoom of 1 means it just fits.
public enum PhotoZoom {
    /// The largest size of this shape inside `space`.
    public static func fit(width: Int, height: Int, in space: CGSize) -> CGSize {
        guard width > 0, height > 0, space.width > 0, space.height > 0 else { return .zero }
        let scale = min(space.width / Double(width), space.height / Double(height))
        return CGSize(width: Double(width) * scale, height: Double(height) * scale)
    }

    /// The zoom at which one pixel of the photo is one pixel of the screen; may be below 1 for a small one.
    public static func actualSize(width: Int, fit: CGSize, screenScale: Double) -> Double {
        fit.width > 0 ? Double(width) / (fit.width * screenScale) : 1
    }

    /// Small photos can be enlarged too.
    public static func limit(actualSize: Double) -> Double { max(4, actualSize * 3) }

    /// What a double click changes the zoom to.
    public static func toggled(_ zoom: Double, actualSize: Double) -> Double { zoom > 1.01 ? 1 : max(2, actualSize) }

    /// One press of ⌘+ or ⌘−.
    public static func stepped(_ zoom: Double, larger: Bool, limit: Double) -> Double {
        min(max(larger ? zoom * 1.5 : zoom / 1.5, 1), limit)
    }
}
