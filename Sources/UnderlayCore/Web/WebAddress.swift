import Foundation

/// Where words from the address field are looked up. Brave Search unless the user chose another in Settings; a choice
/// that is no longer offered (Bing, before 2026-12-15) also counts as Brave.
public enum WebSearch: String, CaseIterable, Identifiable, Sendable {
    case brave, google, duckDuckGo

    public static let standard = WebSearch.brave

    public var id: Self { self }

    public var title: String {
        switch self {
        case .brave: "Brave Search"
        case .google: "Google"
        case .duckDuckGo: "DuckDuckGo"
        }
    }

    public func url(for words: String) -> URL? {
        let page = switch self {
        case .brave: "https://search.brave.com/search"
        case .google: "https://www.google.com/search"
        case .duckDuckGo: "https://duckduckgo.com/"
        }
        // "+" would be read as a space.
        guard let words = words.addingPercentEncoding(withAllowedCharacters: .alphanumerics) else { return nil }
        return URL(string: "\(page)?q=\(words)")
    }
}

/// What the browser panel opens.
public enum WebAddress {
    public enum Decision: Equatable, Sendable {
        case load
        /// The same page over a secure connection.
        case instead(URL)
        /// In another app.
        case openOutside(URL)
        /// The kind of link to name to the user, or nil if it isn't worth a message.
        case refuse(String?)
    }

    /// An address as people type it, or else words to search for. Nil for nothing.
    public static func url(typed: String, search: WebSearch) -> URL? {
        let text = typed.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }
        return address(text) ?? search.url(for: text)
    }

    /// `isLink` is whether the user clicked a link.
    public static func decide(_ url: URL, isMainFrame: Bool, isLink: Bool) -> Decision {
        let scheme = url.scheme?.lowercased()
        guard isMainFrame else { return ["https", "http", "about", "data", "blob"].contains(scheme) ? .load : .refuse(nil) }
        switch scheme {
        case "https", "about", "blob": return .load
        case "http": return isLocal(url.host()) ? .load : secured(url).map(Decision.instead) ?? .refuse("http")
        // A page can't start Mail by itself.
        case "mailto": return isLink ? .openOutside(url) : .refuse(nil)
        default: return .refuse(scheme)
        }
    }

    // MARK: Private

    private static func address(_ text: String) -> URL? {
        guard !text.contains(where: \.isWhitespace) else { return nil }
        let hasScheme = text.lowercased().hasPrefix("https://") || text.lowercased().hasPrefix("http://")
        guard let url = URL(string: hasScheme ? text : "https://" + text), let host = url.host()?.lowercased(), url.user() == nil else { return nil }
        guard !isLocal(host) else {
            var parts = URLComponents(url: url, resolvingAgainstBaseURL: false)
            if !hasScheme { parts?.scheme = "http" }
            return parts?.url
        }
        guard hasScheme || isHost(host) else { return nil }
        return secured(url)
    }

    /// Whether it looks like a site's name and not like a word or a number.
    private static func isHost(_ host: String) -> Bool {
        let labels = host.split(separator: ".", omittingEmptySubsequences: false)
        guard labels.count > 1, labels.allSatisfy({ !$0.isEmpty }), let last = labels.last else { return false }
        if labels.count == 4, labels.allSatisfy({ Int($0).map((0...255).contains) ?? false }) { return true }
        return last.count > 1 && (last.hasPrefix("xn--") || last.allSatisfy(\.isLetter))
    }

    /// This Mac, as for a site someone is building.
    private static func isLocal(_ host: String?) -> Bool { ["localhost", "127.0.0.1", "[::1]", "::1"].contains(host?.lowercased()) }

    private static func secured(_ url: URL) -> URL? {
        guard url.scheme?.lowercased() == "http" else { return url }
        var parts = URLComponents(url: url, resolvingAgainstBaseURL: false)
        parts?.scheme = "https"
        if parts?.port == 80 { parts?.port = nil }
        return parts?.url
    }
}
