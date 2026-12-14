import Foundation

/// A web app that has a panel of its own, and what may load there.
public struct WebSite: Equatable, Sendable {
    public enum Decision: Equatable, Sendable {
        case load
        /// A window of the app's own, such as a message.
        case openWindow
        /// In the user's browser.
        case openOutside(URL)
        /// The kind of link to name to the user, or nil if it isn't worth a message.
        case refuse(String?)
    }

    public let name: String
    public let start: URL
    /// Beginnings of addresses, without "https://", up to a slash.
    private let app: [String]
    /// Pages of the site that belong to signing in, also when the app itself goes there.
    private let signIn: [String]
    /// Opens the site's own Mac app, which is not wanted here.
    private let appScheme: String?
    private let refusal: String?
    /// Whether pages of the app that ask for a new window take the place of the one that is open.
    public let staysInPlace: Bool

    public static let gmail = WebSite(name: "Gmail", start: URL(string: "https://mail.google.com/mail/")!, app: ["mail.google.com/"],
                                      signIn: ["accounts.google.com/"], appScheme: nil, refusal: "/signin/rejected", staysInPlace: false)
    /// With the documents it opens.
    public static let drive = WebSite(name: "Drive", start: URL(string: "https://drive.google.com/drive/recent")!,
                                      app: ["drive.google.com/", "docs.google.com/", "drive.usercontent.google.com/"],
                                      signIn: ["accounts.google.com/"], appScheme: nil, refusal: "/signin/rejected", staysInPlace: true)
    public static let maps = WebSite(name: "Maps", start: URL(string: "https://www.google.com/maps")!, app: ["www.google.com/maps/", "maps.google.com/"],
                                     signIn: ["accounts.google.com/", "consent.google.com/"], appScheme: "comgooglemaps", refusal: "/signin/rejected",
                                     staysInPlace: true)
    /// A part of the Claude panel.
    public static let duet = WebSite(name: "Claude Duet", start: URL(string: "https://claude.ai/messages")!, app: ["claude.ai/"],
                                     signIn: ["claude.ai/login/", "claude.ai/magic-link/", "claude.ai/sso/", "claude.ai/logout/", "accounts.google.com/",
                                              "appleid.apple.com/"],
                                     appScheme: "claude", refusal: "/signin/rejected", staysInPlace: false)
    public static let slack = WebSite(name: "Slack", start: URL(string: "https://app.slack.com/client")!, app: ["app.slack.com/client/"],
                                      signIn: ["app.slack.com/workspace-signin/", "slack.com/signin/", "slack.com/workspace-signin/", "slack.com/get-started/"],
                                      appScheme: "slack", refusal: nil, staysInPlace: false)

    /// Whether this is the app itself, rather than the way there.
    public func isApp(_ url: URL) -> Bool { matches(url, app) && !matches(url, signIn) }

    /// Whether the site says here that it doesn't let this kind of browser in.
    public func isRefusal(_ url: URL) -> Bool { refusal.map { matches(url, signIn) && url.path().contains($0) } ?? false }

    /// `page` is what the tab shows now, nil at the beginning.
    ///
    /// The app stays here, and links in mail and messages go to the browser. Away from the app the user is signing in, which
    /// can lead over pages of a school or company that nobody knows beforehand, so there every secure page loads.
    public func decide(_ url: URL, from page: URL?, isMainFrame: Bool, opensWindow: Bool) -> Decision {
        let scheme = url.scheme?.lowercased()
        guard isMainFrame || opensWindow else {
            return ["https", "about", "data", "blob"].contains(scheme) ? .load : .refuse(nil)
        }
        let here: Decision = opensWindow ? .openWindow : .load
        switch scheme {
        case "about": return here
        case "blob":
            // Something the page made itself, such as a download.
            let maker = URL(string: String(url.absoluteString.dropFirst("blob:".count)))
            return maker?.host() == page?.host() && maker?.scheme == "https" ? here : .refuse("blob")
        case "https", "http":
            if matches(url, app) { return staysInPlace ? .load : here }
            if matches(url, signIn) { return here }
            if let page, isApp(page) { return .openOutside(url) }
            return scheme == "https" ? here : .refuse(nil)
        case "mailto": return .openOutside(url)
        default: return .refuse(scheme == appScheme ? nil : scheme)
        }
    }

    private func matches(_ url: URL, _ beginnings: [String]) -> Bool {
        guard url.scheme?.lowercased() == "https", url.user() == nil, url.port == nil, let host = url.host()?.lowercased() else { return false }
        let address = host + url.path() + (url.path().hasSuffix("/") ? "" : "/")
        return beginnings.contains { address.hasPrefix($0) }
    }
}
