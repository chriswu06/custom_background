import Foundation

/// A file or folder in the list. Only what Spotlight says about it; nothing is read from the file.
public struct FileItem: Identifiable, Equatable, Sendable {
    public let url: URL
    /// A uniform type identifier, such as "public.folder".
    public let type: String?
    public let lastUsed: Date?

    public init(url: URL, type: String? = nil, lastUsed: Date?) {
        self.url = url
        self.type = type
        self.lastUsed = lastUsed
    }

    public var id: String { path }
    public var path: String { url.path(percentEncoded: false).droppingSlash }
    public var name: String { url.lastPathComponent }
    public var isFolder: Bool { type == "public.folder" }

    /// Where it is, such as "~/Documents".
    public func folder(home: String) -> String {
        let folder = url.deletingLastPathComponent().path(percentEncoded: false).droppingSlash
        let cloud = home + "/" + FileRules.cloud
        for (start, name) in [(cloud, "iCloud Drive"), (home, "~")] where folder == start || folder.hasPrefix(start + "/") {
            return name + folder.dropFirst(start.count)
        }
        return folder
    }
}

extension String {
    /// "/a/b/" as "/a/b".
    var droppingSlash: String { count > 1 && hasSuffix("/") ? String(dropLast()) : self }
}

public enum FileRules {
    static let cloud = "Library/Mobile Documents/com~apple~CloudDocs"
    /// Folders that look like one file, and whose insides are nobody's business.
    private static let packages: Set<String> = ["app", "photoslibrary", "xcodeproj", "xcworkspace", "playground", "framework", "bundle", "rtfd",
                                                "pages", "numbers", "key", "logicx", "band", "fcpbundle", "imovielibrary", "tvlibrary", "musiclibrary"]
    private static let machineFolders: Set<String> = ["node_modules", "DerivedData", "__pycache__"]

    /// Whether it is something the user would look for.
    public static func isListed(_ path: String, home: String) -> Bool {
        guard path.hasPrefix(home + "/") else { return false }
        var inside = path.dropFirst(home.count + 1)
        if inside.hasPrefix(cloud + "/") {
            inside = inside.dropFirst(cloud.count + 1)
        } else if inside == "Library" || inside.hasPrefix("Library/") {
            return false
        }
        let parts = inside.split(separator: "/")
        guard let last = parts.last, !last.lowercased().hasSuffix(".app") else { return false }
        return !parts.contains { $0.hasPrefix(".") || machineFolders.contains(String($0)) }
            && !parts.dropLast().contains { packages.contains(($0 as NSString).pathExtension.lowercased()) }
    }

    /// All of them have to be in the name. Empty while there is too little to look for.
    static func words(in query: String) -> [String] {
        let words = query.split(whereSeparator: \.isWhitespace).map(String.init)
        return words.reduce(0) { $0 + $1.count } >= 2 ? words : []
    }
}
