import CoreServices
import Foundation

/// Reports changes to a few paths, however another tool makes them. It watches the folders, since
/// the files are replaced, and also works for ones that don't exist yet.
final class FolderWatcher: @unchecked Sendable {
    private let onChange: @Sendable () -> Void
    private let queue = DispatchQueue(label: "Underlay.notes.watcher")
    // Used on `queue` only.
    private var stream: FSEventStreamRef?
    private var folders: Set<String> = []
    private var paths: Set<String> = []

    init(onChange: @escaping @Sendable () -> Void) { self.onChange = onChange }

    deinit { if let stream { Self.end(stream) } }

    /// Watches `folders` for changes to `paths` (real paths). True if it had to start again, so that
    /// a change may have been missed.
    func watch(_ folders: Set<String>, for paths: Set<String>) -> Bool {
        queue.sync {
            self.paths = paths
            guard folders != self.folders || stream == nil else { return false }
            stopStream()
            self.folders = folders
            startStream()
            return true
        }
    }

    func stop() { queue.sync { stopStream() } }

    private func stopStream() {
        if let stream { Self.end(stream) }
        stream = nil
    }

    private static func end(_ stream: FSEventStreamRef) {
        FSEventStreamStop(stream)
        FSEventStreamInvalidate(stream)
        FSEventStreamRelease(stream)
    }

    private func startStream() {
        /// Weak, so that an event on its way can't reach a watcher that is gone.
        final class Target { weak var watcher: FolderWatcher? }
        let target = Target()
        target.watcher = self
        var context = FSEventStreamContext(version: 0, info: Unmanaged.passRetained(target).toOpaque(), retain: nil,
                                           release: { Unmanaged<AnyObject>.fromOpaque($0!).release() }, copyDescription: nil)
        let flags = kFSEventStreamCreateFlagUseCFTypes | kFSEventStreamCreateFlagFileEvents
            | kFSEventStreamCreateFlagWatchRoot | kFSEventStreamCreateFlagNoDefer
        stream = FSEventStreamCreate(nil, { _, info, count, paths, flags, _ in
            let target = Unmanaged<Target>.fromOpaque(info!).takeUnretainedValue()
            let paths = unsafeBitCast(paths, to: NSArray.self) as? [String] ?? []
            target.watcher?.received(paths, flags: Array(UnsafeBufferPointer(start: flags, count: count)))
        }, &context, Array(folders) as CFArray, FSEventStreamEventId(kFSEventStreamEventIdSinceNow), 0.1,
                                     FSEventStreamCreateFlags(flags))
        guard let stream else { return }
        FSEventStreamSetDispatchQueue(stream, queue)
        FSEventStreamStart(stream)
    }

    private func received(_ changed: [String], flags: [FSEventStreamEventFlags]) {
        // Events were dropped, or a watched folder was moved.
        let unclear = FSEventStreamEventFlags(kFSEventStreamEventFlagMustScanSubDirs | kFSEventStreamEventFlagRootChanged)
        let isMoved = flags.contains { $0 & FSEventStreamEventFlags(kFSEventStreamEventFlagRootChanged) != 0 }
        if isMoved { folders = [] } // the next `watch` follows the path again
        if flags.contains(where: { $0 & unclear != 0 }) || changed.contains(where: paths.contains) { onChange() }
    }
}
