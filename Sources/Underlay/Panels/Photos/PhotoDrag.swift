import AppKit
import UniformTypeIdentifiers
import UnderlayCore

/// Takes a photo's file to another app.
@MainActor
enum PhotoDrag {
    static func begin(_ item: PhotoItem, model: PhotosModel, from view: NSView & NSDraggingSource, frame: NSRect, event: NSEvent, image: CGImage?) {
        let dragged = NSDraggingItem(pasteboardWriter: provider(item, model: model))
        let scale = min(1, 160 / max(frame.width, frame.height, 1))
        let size = NSSize(width: frame.width * scale, height: frame.height * scale)
        let point = view.convert(event.locationInWindow, from: nil)
        dragged.setDraggingFrame(NSRect(x: point.x - size.width / 2, y: point.y - size.height / 2, width: size.width, height: size.height),
                                 contents: image.map { NSImage(cgImage: $0, size: size) })
        view.beginDraggingSession(with: [dragged], event: event, source: view)
    }

    static func provider(_ item: PhotoItem, model: PhotosModel) -> NSFilePromiseProvider {
        let file = model.source.fileInfo(of: item)
        let promise = PhotoPromise(name: file.name) { [weak model] url in
            guard let model else { throw PhotoError.missing }
            try await model.write(item, to: url)
        }
        // Any other type than one for files would end the app.
        let type = UTType(file.type).flatMap { $0.conforms(to: .data) ? $0 : nil } ?? (item.isVideo ? .movie : .image)
        let provider = NSFilePromiseProvider(fileType: type.identifier, delegate: promise)
        provider.userInfo = promise // its delegate is weak
        return provider
    }
}

/// Writes the file once it was dropped. The original may still have to come from iCloud then.
final class PhotoPromise: NSObject, NSFilePromiseProviderDelegate, Sendable {
    private let name: String
    private let write: @MainActor @Sendable (URL) async throws -> Void
    /// Not the main queue, which must not be kept waiting.
    private let queue = OperationQueue()

    init(name: String, write: @escaping @MainActor @Sendable (URL) async throws -> Void) {
        self.name = name
        self.write = write
    }

    func filePromiseProvider(_ provider: NSFilePromiseProvider, fileNameForType type: String) -> String { name }

    func operationQueue(for provider: NSFilePromiseProvider) -> OperationQueue { queue }

    func filePromiseProvider(_ provider: NSFilePromiseProvider, writePromiseTo url: URL) async throws { try await write(url) }
}
