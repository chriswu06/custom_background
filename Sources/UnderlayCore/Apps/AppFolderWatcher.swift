import CoreServices
import Foundation

/// Reports when something changes in folders or anywhere below them.
@MainActor
public final class AppFolderWatcher {
    private let folders: [URL]
    private let latency: TimeInterval
    private let onChange: @MainActor () -> Void
    private nonisolated(unsafe) var stream: FSEventStreamRef?

    /// - Parameter latency: Changes closer together than this many seconds are reported together.
    public init(folders: [URL], latency: TimeInterval, onChange: @escaping @MainActor () -> Void) {
        self.folders = folders
        self.latency = latency
        self.onChange = onChange
    }

    deinit { Self.end(stream) }

    public func start() {
        guard stream == nil else { return }
        // Unretained is safe: the stream ends before the watcher does, and both use the main queue.
        var context = FSEventStreamContext(version: 0, info: Unmanaged.passUnretained(self).toOpaque(),
                                           retain: nil, release: nil, copyDescription: nil)
        stream = FSEventStreamCreate(nil, { _, info, _, _, _, _ in
            guard let info else { return }
            let watcher = Unmanaged<AppFolderWatcher>.fromOpaque(info).takeUnretainedValue()
            MainActor.assumeIsolated { watcher.onChange() }
        }, &context, folders.map(\.path) as CFArray, FSEventStreamEventId(kFSEventStreamEventIdSinceNow), latency,
                                     FSEventStreamCreateFlags(kFSEventStreamCreateFlagNone))
        guard let stream else { return }
        FSEventStreamSetDispatchQueue(stream, .main)
        FSEventStreamStart(stream)
    }

    public func stop() {
        Self.end(stream)
        stream = nil
    }

    private nonisolated static func end(_ stream: FSEventStreamRef?) {
        guard let stream else { return }
        FSEventStreamStop(stream)
        FSEventStreamInvalidate(stream)
        FSEventStreamRelease(stream)
    }
}
