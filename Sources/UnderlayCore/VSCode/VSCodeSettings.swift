import Foundation

/// What the VS Code panel remembers.
public final class VSCodeSettings {
    private let defaults: UserDefaults

    private enum Key: String, CaseIterable {
        case hasAgreed, port, lastFolder, chosenFolder
        var name: String { "vscode.\(rawValue)" }
    }

    public init(defaults: UserDefaults = .standard) { self.defaults = defaults }

    /// Whether the user agreed to Microsoft's terms for the server.
    public var hasAgreed: Bool {
        get { defaults.bool(forKey: Key.hasAgreed.name) }
        set { defaults.set(newValue, forKey: Key.hasAgreed.name) }
    }

    var port: Int? {
        get { defaults.object(forKey: Key.port.name) as? Int }
        set { defaults.set(newValue, forKey: Key.port.name) }
    }

    /// The folder or workspace file that was open last.
    public var lastFolder: String? {
        get { defaults.string(forKey: Key.lastFolder.name) }
        set { defaults.set(newValue, forKey: Key.lastFolder.name) }
    }

    /// The folder to start with instead of the last one.
    public var chosenFolder: String? {
        get { defaults.string(forKey: Key.chosenFolder.name) }
        set { defaults.set(newValue, forKey: Key.chosenFolder.name) }
    }

    public var folderAtStart: String? { chosenFolder ?? lastFolder }

    func forget() { Key.allCases.forEach { defaults.removeObject(forKey: $0.name) } }
}
