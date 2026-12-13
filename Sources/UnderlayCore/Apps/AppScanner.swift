import Foundation

/// Finds the installed apps. Reads the disk, so it should run off the main thread.
public struct AppScanner: Sendable {
    private let folders: [URL]
    private let apps: [URL]
    private let finderName: @Sendable (URL) -> String
    /// How far below a folder to look. Some apps keep thousands of files next to them.
    private static let maximumDepth = 3

    /// Looks in `folders` and their subfolders, and adds `apps`. If an app is there more than once, the
    /// first folder wins, then the copy that is less deep.
    /// - Parameter finderName: The name Finder shows. Asking macOS for it also registers the app with
    ///   Launch Services, so tests must not do that with made-up apps.
    public init(folders: [URL], apps: [URL] = [],
                finderName: @escaping @Sendable (URL) -> String = { localizedName(of: $0) }) {
        self.folders = folders
        self.apps = apps
        self.finderName = finderName
    }

    public static func localizedName(of url: URL) -> String {
        (try? url.resourceValues(forKeys: [.localizedNameKey]))?.localizedName ?? url.lastPathComponent
    }

    public static let standardFolders = [
        URL(filePath: "/Applications", directoryHint: .isDirectory),
        URL(filePath: "/System/Applications", directoryHint: .isDirectory),
        URL.homeDirectory.appending(path: "Applications", directoryHint: .isDirectory),
    ]

    public static let standard = AppScanner(folders: standardFolders,
                                            apps: [URL(filePath: "/System/Library/CoreServices/Finder.app")])

    /// Every app once, in Finder's order.
    public func scan() -> [InstalledApp] {
        var seen = Set<String>()
        return (folders.flatMap(apps(in:)) + apps.compactMap(app(at:)))
            .filter { seen.insert($0.id).inserted }
            .sorted { a, b in
                let order = a.name.localizedStandardCompare(b.name)
                return order == .orderedSame ? a.url.path < b.url.path : order == .orderedAscending
            }
    }

    private static let keys: Set<URLResourceKey> = [.isDirectoryKey, .isPackageKey, .isSymbolicLinkKey, .isHiddenKey]

    /// Level by level, so that the less deep copy of an app comes first.
    private func apps(in folder: URL) -> [InstalledApp] {
        var found: [InstalledApp] = []
        var level = [folder]
        for _ in 0...Self.maximumDepth {
            var next: [URL] = []
            for item in level.flatMap(Self.contents(of:)) {
                if item.pathExtension.lowercased() == "app" {
                    if let app = app(at: item) { found.append(app) }
                } else if Self.isPlainFolder(item) {
                    next.append(item)
                }
            }
            level = next
        }
        return found
    }

    /// Empty for a folder that is missing or can't be read.
    private static func contents(of folder: URL) -> [URL] {
        let items = try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: Array(keys))
        return (items ?? []).sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
    }

    /// Links to folders are left out: one can lead back up, or to a disk full of files.
    private static func isPlainFolder(_ url: URL) -> Bool {
        guard let values = try? url.resourceValues(forKeys: keys) else { return false }
        return values.isDirectory == true && values.isPackage != true && values.isSymbolicLink != true && values.isHidden != true
    }

    /// Nil if `url` is not an app that can be opened, or one that never shows anything.
    private func app(at url: URL) -> InstalledApp? {
        guard !url.lastPathComponent.hasPrefix("."),
              let values = try? url.resourceValues(forKeys: Self.keys),
              !Self.isHidden(url, values),
              let (info, modified) = Self.info(of: url),
              !Self.isTrue(info["LSBackgroundOnly"]) else { return nil }
        let name = finderName(url)
        return InstalledApp(bundleID: info["CFBundleIdentifier"] as? String,
                            name: name.lowercased().hasSuffix(".app") ? String(name.dropLast(4)) : name,
                            url: url, modified: modified)
    }

    /// Safari is a hidden link to a visible app, so for a link only the app counts.
    private static func isHidden(_ url: URL, _ values: URLResourceValues) -> Bool {
        guard values.isSymbolicLink == true else { return values.isHidden == true }
        return (try? url.resolvingSymlinksInPath().resourceValues(forKeys: [.isHiddenKey]))?.isHidden ?? true
    }

    /// Info.plist and its date. An iPhone app has it in the app inside its wrapper. An app that is
    /// still being copied may have none.
    private static func info(of app: URL) -> ([String: Any], Date?)? {
        for place in ["Contents/Info.plist", "WrappedBundle/Info.plist"] {
            let file = app.appending(path: place, directoryHint: .notDirectory)
            guard let data = try? Data(contentsOf: file),
                  let plist = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any] else { continue }
            return (plist, (try? file.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate)
        }
        return nil
    }

    /// Older apps write these flags as text.
    private static func isTrue(_ value: Any?) -> Bool {
        (value as? NSNumber)?.boolValue ?? (value as? NSString)?.boolValue ?? false
    }
}
