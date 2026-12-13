import Foundation
import Testing
@testable import UnderlayCore

@MainActor
@Suite struct AppsFolderWatcherTests {
    @Test func reportsChangesInSubfoldersUntilStopped() async throws {
        let root = FileManager.default.temporaryDirectory.appending(path: "watch-\(UUID().uuidString)", directoryHint: .isDirectory)
        let sub = root.appending(path: "Sub", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: sub, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        var changes = 0
        let watcher = AppFolderWatcher(folders: [root, root.appending(path: "Missing")], latency: 0.05) { changes += 1 }
        watcher.start()
        try await Task.sleep(for: .milliseconds(400))
        changes = 0 // making the folders may have been reported
        try FileManager.default.createDirectory(at: sub.appending(path: "New"), withIntermediateDirectories: true)
        for _ in 1...100 where changes == 0 { try await Task.sleep(for: .milliseconds(50)) }
        #expect(changes > 0)

        watcher.stop()
        changes = 0
        try FileManager.default.createDirectory(at: sub.appending(path: "Other"), withIntermediateDirectories: true)
        try await Task.sleep(for: .milliseconds(500))
        #expect(changes == 0)
    }
}
