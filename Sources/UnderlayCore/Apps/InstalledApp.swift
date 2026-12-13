import Foundation

public struct InstalledApp: Identifiable, Equatable, Sendable {
    public let bundleID: String?
    /// As Finder shows it.
    public let name: String
    public let url: URL
    /// When this version was installed, so that an update also updates the icon.
    public let modified: Date?

    /// The identifier, or the path for an app that has none, such as Steam's shortcuts to games.
    public var id: String { bundleID ?? url.path }

    public init(bundleID: String?, name: String, url: URL, modified: Date? = nil) {
        self.bundleID = bundleID
        self.name = name
        self.url = url
        self.modified = modified
    }
}
