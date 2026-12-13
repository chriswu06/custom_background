import Foundation

/// What the web view may load: the server's own pages, and nothing else in the main frame.
public struct VSCodeWebRules: Equatable, Sendable {
    public enum Decision: Equatable, Sendable {
        case load
        case openOutside(URL)
        /// The kind of link to name to the user, or nil if it isn't worth a message.
        case refuse(String?)
    }

    let port: Int

    public init(port: Int) { self.port = port }

    public func decide(_ url: URL, isMainFrame: Bool, isClick: Bool) -> Decision {
        if isOwn(url) { return .load }
        if isMainFrame { return leaving(url) ?? .refuse(url.scheme) }
        if isFrameOfVSCode(url) { return .load }
        return (isClick ? leaving(url) : nil) ?? .refuse(nil)
    }

    private func isOwn(_ url: URL) -> Bool {
        url.scheme == "http" && url.host() == "127.0.0.1" && url.port == port && url.user() == nil
    }

    private func leaving(_ url: URL) -> Decision? {
        ["http", "https", "mailto"].contains(url.scheme) ? .openOutside(url) : nil
    }

    /// Extensions' pages, previews and notebooks run in frames that VS Code loads from a Microsoft
    /// address of their own, to keep them away from the editor. They fill further frames themselves.
    private func isFrameOfVSCode(_ url: URL) -> Bool {
        switch url.scheme {
        case "about", "data": return true
        case "blob":
            guard let inner = URL(string: String(url.absoluteString.dropFirst("blob:".count))) else { return false }
            return isOwn(inner) || isSandbox(inner)
        default: return isSandbox(url)
        }
    }

    private func isSandbox(_ url: URL) -> Bool {
        url.scheme == "https" && url.host()?.hasSuffix(".vscode-cdn.net") == true
    }
}
