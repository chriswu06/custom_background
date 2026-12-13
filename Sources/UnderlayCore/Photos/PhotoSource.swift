import AVFoundation
import CoreGraphics

/// Where the photos come from. It can only be looked at: there is nothing here that changes a library.
@MainActor
public protocol PhotoSource: AnyObject {
    /// Looking at it never makes macOS ask.
    var access: PhotoAccess { get }
    /// Makes macOS ask, the first time. Nothing but this does.
    func requestAccess() async
    /// Called after the library changed. Only once there is access.
    var onChange: (() -> Void)? { get set }

    /// The four built-in ones, then the user's and the shared ones.
    func albums() async -> [PhotoAlbum]
    /// Nil if the album is gone. The same version as before if nothing changed.
    func list(of album: PhotoAlbum.ID) async -> (any PhotoList)?

    /// A small picture. It may come twice, first a rough one and then a better one. It never downloads anything.
    func thumbnail(of item: PhotoItem, pixels: Int, shape: PhotoShape, deliver: @escaping @MainActor (CGImage) -> Void) -> PhotoRequest
    /// Items whose squares will probably be asked for soon, and ones that no longer will.
    func prepare(_ soon: [PhotoItem], forget: [PhotoItem], pixels: Int)

    // These may download the original. `progress` goes from 0 to 1, and is only called during a download.
    // Cancelling the task cancels them.

    /// The whole picture, at least `pixels` long at its longer side, or as large as there is.
    func picture(of item: PhotoItem, pixels: Int?, progress: @escaping PhotoProgress) async throws(PhotoError) -> CGImage
    func movie(of item: PhotoItem, progress: @escaping PhotoProgress) async throws(PhotoError) -> PhotoMovie
    /// Writes the moving part of a Live Photo to a new file.
    func writeMotion(of item: PhotoItem, to file: URL, progress: @escaping PhotoProgress) async throws(PhotoError)
    /// Writes the photo or video at full quality to a new file.
    func writeFile(of item: PhotoItem, to file: URL, progress: @escaping PhotoProgress) async throws(PhotoError)
    /// The name and type that file has.
    func fileInfo(of item: PhotoItem) -> PhotoFileInfo

    func stop()
}

public enum PhotoShape: Sendable {
    /// Fills a square, so the ends of a longer picture may be missing.
    case square
    /// Fits into it.
    case whole
}

public typealias PhotoProgress = @MainActor @Sendable (Double) -> Void

/// A thumbnail on its way.
@MainActor
public final class PhotoRequest {
    private var onCancel: (() -> Void)?

    public init(onCancel: @escaping () -> Void = {}) { self.onCancel = onCancel }

    public func cancel() {
        onCancel?()
        onCancel = nil
    }
}

/// Handed over once, from the source to the player.
public struct PhotoMovie: @unchecked Sendable {
    public let asset: AVAsset
    /// Keeps the sound of slow motion right.
    public let audioMix: AVAudioMix?

    public init(asset: AVAsset, audioMix: AVAudioMix? = nil) {
        self.asset = asset
        self.audioMix = audioMix
    }
}
