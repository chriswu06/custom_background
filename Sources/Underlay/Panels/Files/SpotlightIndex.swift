import Foundation
import UnderlayCore

/// Asks Spotlight, which knows the names without Underlay looking into any folder.
@MainActor
final class SpotlightIndex: FileIndex {
    /// Most matches of a common word are in folders that are left out later.
    private static let limit = 8000
    private static let patience = Duration.seconds(4)

    private let home: String

    init(home: String) { self.home = home }

    func recents(since: Date) async -> [FileItem] {
        await run(NSPredicate(format: "%K >= %@", NSMetadataItemLastUsedDateKey, since as NSDate))
    }

    func find(_ words: [String], usedOnly: Bool) async -> [FileItem] {
        var conditions = words.map { NSPredicate(format: "%K CONTAINS[cd] %@", NSMetadataItemFSNameKey, $0) }
        if usedOnly { conditions.append(NSPredicate(format: "%K >= %@", NSMetadataItemLastUsedDateKey, Date(timeIntervalSince1970: 0) as NSDate)) }
        // Spotlight raises an exception for an "and" of only one.
        return await run(conditions.count == 1 ? conditions[0] : NSCompoundPredicate(andPredicateWithSubpredicates: conditions))
    }

    private func run(_ predicate: NSPredicate) async -> [FileItem] {
        let query = NSMetadataQuery()
        query.predicate = predicate
        query.searchScopes = [NSMetadataQueryUserHomeScope]
        query.notificationBatchingInterval = 0.1
        guard query.start() else { return [] }
        defer { query.stop() }
        let start = ContinuousClock.now
        // Spotlight fills the list while this waits.
        while query.isGathering || !query.isStarted, query.resultCount < Self.limit, ContinuousClock.now - start < Self.patience {
            do { try await Task.sleep(for: .milliseconds(25)) } catch { return [] }
        }
        query.disableUpdates()
        return (0..<min(query.resultCount, Self.limit)).compactMap { index in
            guard let item = query.result(at: index) as? NSMetadataItem,
                  let path = item.value(forAttribute: NSMetadataItemPathKey) as? String, FileRules.isListed(path, home: home) else { return nil }
            return FileItem(url: URL(filePath: path, directoryHint: .notDirectory), type: item.value(forAttribute: NSMetadataItemContentTypeKey) as? String,
                            lastUsed: item.value(forAttribute: NSMetadataItemLastUsedDateKey) as? Date)
        }
    }
}

/// Files that don't exist, for the demo.
@MainActor
final class DemoFileIndex: FileIndex {
    static let home = "/Users/demo"

    private let items: [FileItem] = [
        ("Documents/Boat weekend.pages", "com.apple.iwork.pages.sffpages", 0.4), ("Desktop/Harbor map.png", "public.png", 2),
        ("Studio/website", "public.folder", 3), ("Studio/website/index.html", "public.html", 5), ("Downloads/Invoice 204.pdf", "com.adobe.pdf", 22),
        ("Documents/Budget 2026.numbers", "com.apple.iwork.numbers.sffnumbers", 30), ("Documents/Recipes", "public.folder", 50),
        ("Library/Mobile Documents/com~apple~CloudDocs/Packing list.txt", "public.plain-text", 75),
        ("Documents/Talk/Slides draft.key", "com.apple.iwork.keynote.sffkey", 120), ("Music/Demo take 3.wav", "com.microsoft.waveform-audio", 190),
    ].map { FileItem(url: URL(filePath: home + "/" + $0.0, directoryHint: .notDirectory), type: $0.1, lastUsed: .now - $0.2 * 3600) }

    func recents(since: Date) async -> [FileItem] { items }

    func find(_ words: [String], usedOnly: Bool) async -> [FileItem] {
        items.filter { item in words.allSatisfy(item.name.localizedStandardContains) }
    }
}
