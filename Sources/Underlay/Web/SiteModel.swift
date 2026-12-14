import AppKit
import UnderlayCore
import WebKit

/// A web app with a panel of its own: its page, its sign-in and what is unread. The panel and its settings share one.
@MainActor @Observable
final class SiteModel {
    enum Phase: Equatable {
        /// Nothing is loaded.
        case off
        case shown
        case failed(String)
        /// The site said that it doesn't let this kind of browser in.
        case refused
    }

    let site: WebSite
    let panel: PanelID
    let isDemo: Bool
    private(set) var phase = Phase.off
    /// Whose page this is, unless it is the app itself.
    private(set) var host: String?
    /// Something the user should know while the page stays open.
    var notice: String?
    private(set) var isForgetting = false
    /// Whether to load the page when Underlay starts, so that the tab can say what is unread.
    var countsFromStart: Bool { didSet { defaults.set(countsFromStart, forKey: key("countsFromStart")) } }

    @ObservationIgnored var context: PanelContext?
    @ObservationIgnored private(set) var page: SitePage?
    @ObservationIgnored weak var demoView: WKWebView?
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let dataStore: () -> WKWebsiteDataStore
    /// Nil for a site with nothing to count.
    @ObservationIgnored private let countUnread: (@MainActor (WKWebView) async -> TabBadge?)?
    @ObservationIgnored private let store: UUID
    @ObservationIgnored private var counting: Task<Void, Never>?
    @ObservationIgnored private var starting: Task<Void, Never>?

    /// `store` names where cookies and the like are kept. Sites with the same one share their sign-in.
    init(_ site: WebSite, panel: PanelID, store: UUID, isDemo: Bool, countUnread: (@MainActor (WKWebView) async -> TabBadge?)?) {
        self.site = site
        self.panel = panel
        self.isDemo = isDemo
        self.countUnread = countUnread
        self.store = store
        defaults = isDemo ? UserDefaults() : .standard
        dataStore = { isDemo ? .nonPersistent() : WKWebsiteDataStore(forIdentifier: store) }
        countsFromStart = isDemo || defaults.object(forKey: "\(panel.rawValue).countsFromStart") as? Bool ?? true
    }

    var hasUnread: Bool { countUnread != nil }

    private func key(_ name: String) -> String { "\(panel.rawValue).\(name)" }

    /// True once the app itself was on screen, until the user signs out.
    private var isSignedIn: Bool {
        get { defaults.bool(forKey: key("isSignedIn")) }
        set { if newValue != isSignedIn { defaults.set(newValue, forKey: key("isSignedIn")) } }
    }

    // MARK: The page

    /// Called when Underlay starts and after changes in Settings.
    func follow(isOn: Bool, context: PanelContext) {
        self.context = context
        guard isOn, !isDemo else {
            if isDemo, isOn, hasUnread { context.overlay.badges[panel] = panel == .gmail ? TabBadge.count(3) : .dot }
            return
        }
        guard hasUnread, countsFromStart, isSignedIn, page == nil, starting == nil else { return }
        starting = Task { [weak self] in
            // After everything the user waits for.
            try? await Task.sleep(for: .seconds(8))
            guard !Task.isCancelled else { return }
            self?.starting = nil
            self?.load()
        }
    }

    /// Goes to a page of the site.
    func show(_ url: URL) {
        guard site.isApp(url) else { return }
        if let page {
            phase = .shown
            page.open(url)
        } else {
            load(url)
        }
    }

    func load(_ url: URL? = nil) {
        guard page == nil, !isDemo, !isForgetting else { return }
        let page = SitePage(site: site, dataStore: dataStore())
        page.onLeave = { [weak self] in self?.openOutside($0) }
        page.onNotice = { [weak self] in self?.notice = $0 }
        page.onFailure = { [weak self] in self?.phase = .failed($0) }
        page.onChange = { [weak self] in self?.pageChanged() }
        self.page = page
        phase = .shown
        page.open(url)
        guard hasUnread else { return }
        counting = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(60))
                await self?.count()
            }
        }
    }

    func reload() {
        guard let page else { return load() }
        notice = nil
        phase = .shown
        page.reload()
    }

    func goBack() { page?.webView.goBack() }

    func shutDown() {
        starting?.cancel()
        starting = nil
        counting?.cancel()
        counting = nil
        page?.close()
        page = nil
        host = nil
        notice = nil
        phase = .off
        context?.overlay.badges[panel] = nil
    }

    private func pageChanged() {
        guard let page, let address = page.address else { return }
        let isApp = site.isApp(address)
        host = isApp ? nil : address.host()
        if site.isRefusal(address) { phase = .refused } else if phase != .shown { phase = .shown }
        guard isApp else {
            context?.overlay.badges[panel] = nil
            // A short detour comes back by itself.
            Task { [weak self] in
                try? await Task.sleep(for: .seconds(20))
                if let self, self.host != nil { self.isSignedIn = false }
            }
            return
        }
        Task { [weak self] in
            // Without a sign-in the app sends you away at once.
            try? await Task.sleep(for: .seconds(2))
            guard let self, self.page != nil, self.host == nil else { return }
            self.isSignedIn = true
            await self.count()
        }
    }

    private func count() async {
        guard let countUnread, let page, host == nil, page.address != nil, let badge = await countUnread(page.webView), self.page === page, host == nil else { return }
        if context?.overlay.badges[panel] != badge { context?.overlay.badges[panel] = badge }
    }

    /// Front would cover the browser.
    func openOutside(_ url: URL) {
        guard !isDemo else { return }
        context?.showTranslucent()
        NSWorkspace.shared.open(url)
    }

    /// Signs out and deletes everything the site stored here.
    func forget() {
        guard !isDemo, !isForgetting else { return }
        let models = [Self.gmail, .slack, .drive, .duet, .maps, .github].filter { $0.store == store }
        for model in models {
            model.isForgetting = true
            model.shutDown()
            model.isSignedIn = false
        }
        Task {
            await dataStore().removeData(ofTypes: WKWebsiteDataStore.allWebsiteDataTypes(), modifiedSince: .distantPast)
            models.forEach { $0.isForgetting = false }
        }
    }
}

// MARK: - The sites

extension SiteModel {
    /// Google's sites share a sign-in.
    private static let google = UUID(uuidString: "B0D6A1F2-8C34-4E57-9A0B-5F21C7E3D846")!
    private static let slackStore = UUID(uuidString: "3F9C27D5-61BE-4A08-B7D3-E84A0C159F62")!
    private static let wazeStore = UUID(uuidString: "C4E7B1A8-2D90-4B6F-A5F3-09D8E61C7B24")!
    private static let gitHubStore = UUID(uuidString: "8D3A6F15-B7C2-4E90-9F48-2A51C0D7E36B")!
    private static let claudeStore = UUID(uuidString: "5AE0D94B-17C6-4F2E-8B39-6C1D72F0A45E")!

    static let gmail = make(.gmail, isDemo: false), gmailDemo = make(.gmail, isDemo: true)
    static let slack = make(.slack, isDemo: false), slackDemo = make(.slack, isDemo: true)
    static let duet = make(.claude, isDemo: false), duetDemo = make(.claude, isDemo: true)
    static let github = make(.github, isDemo: false), githubDemo = make(.github, isDemo: true)
    static let maps = make(.maps, isDemo: false), mapsDemo = make(.maps, isDemo: true)
    static let drive = make(.drive, isDemo: false), driveDemo = make(.drive, isDemo: true)

    private static func make(_ id: PanelID, isDemo: Bool) -> SiteModel {
        switch id {
        case .slack: SiteModel(.slack, panel: id, store: slackStore, isDemo: isDemo) { slackUnread(title: $0.title ?? "") }
        case .claude: SiteModel(.duet, panel: id, store: claudeStore, isDemo: isDemo, countUnread: nil)
        case .github: SiteModel(.github, panel: id, store: gitHubStore, isDemo: isDemo, countUnread: nil)
        case .maps: SiteModel(.maps, panel: id, store: wazeStore, isDemo: isDemo, countUnread: nil)
        case .drive: SiteModel(.drive, panel: id, store: google, isDemo: isDemo, countUnread: nil)
        default: SiteModel(.gmail, panel: id, store: google, isDemo: isDemo, countUnread: unreadMail)
        }
    }

    /// From the feed of the account on screen, which counts the inbox whatever folder is open.
    private static func unreadMail(_ page: WKWebView) async -> TabBadge? {
        let script = "const answer = await fetch(path, { credentials: 'same-origin' }); return answer.ok ? await answer.text() : null"
        let account = page.url?.path().firstMatch(of: #/^/mail/u/\d+/#).map { String($0.output) } ?? "/mail/u/0"
        let feed = try? await page.callAsyncJavaScript(script, arguments: ["path": account + "/feed/atom"], in: nil, contentWorld: .defaultClient)
        return (feed as? String).flatMap(gmailUnread(feed:)) ?? gmailUnread(title: page.title ?? "", address: page.url)
    }
}
