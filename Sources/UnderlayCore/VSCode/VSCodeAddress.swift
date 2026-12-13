import Foundation

/// Where the running server is, and the secret it asks for.
public struct VSCodeAddress: Equatable, Sendable {
    public let port: Int
    let token: String
    /// True if the usual port was taken. The page's own storage belongs to the port, so nothing it
    /// keeps there is found again.
    public let isTemporary: Bool

    init(port: Int, token: String, isTemporary: Bool = false) {
        self.port = port
        self.token = token
        self.isTemporary = isTemporary
    }

    /// The editor with the folder or `.code-workspace` file at `path` open, or an empty window.
    public func url(opening path: String?) -> URL {
        var url = "http://127.0.0.1:\(port)/?tkn=\(token)"
        if let path {
            // `URLComponents` leaves "+" alone, which the page would read as a space.
            let allowed = CharacterSet(charactersIn: "/-._~").union(.alphanumerics.intersection(.init(charactersIn: "\0"..."\u{7f}")))
            let value = path.addingPercentEncoding(withAllowedCharacters: allowed) ?? ""
            url += path.hasSuffix(".code-workspace") ? "&workspace=\(value)" : "&folder=\(value)"
        }
        return URL(string: url)!
    }

    public enum Opened: Equatable, Sendable {
        case item(String)
        case nothing
    }

    /// What a page of the editor has open, or nil if its address does not say.
    public static func opened(in url: URL) -> Opened? {
        for item in URLComponents(url: url, resolvingAgainstBaseURL: false)?.percentEncodedQueryItems ?? [] {
            switch item.name {
            case "ew": return .nothing
            case "folder", "workspace":
                // As web pages read it: "+" is a space, and a plus is "%2B".
                guard let value = item.value?.replacing("+", with: " ").removingPercentEncoding else { continue }
                if value.hasPrefix("/") { return .item(value) }
                // The long form of the same thing.
                if let remote = URLComponents(string: value), remote.scheme == "vscode-remote" { return .item(remote.path) }
            default: continue
            }
        }
        return nil
    }
}
