import AppKit
import SwiftUI
import UnderlayCore
import WebKit

/// A web app as a panel.
class SitePanel: PanelContent {
    class var isBuilt: Bool { true }
    class func model(isDemo: Bool) -> SiteModel { fatalError("Each site has its own") }

    let view: NSView
    private let model: SiteModel

    required init(context: PanelContext) {
        model = Self.model(isDemo: context.isDemo)
        model.context = context
        let hosting = NSHostingView(rootView: SiteView(model: model, overlay: context.overlay))
        hosting.sizingOptions = []
        view = hosting
    }

    var isForWriting: Bool { true }

    func focus() {
        guard let web = model.page?.front ?? model.demoView, web.window != nil else { return }
        view.window?.makeFirstResponder(web)
    }

    func didShow() { model.load() }

    func shutDown() { model.shutDown() }

    class func follow(isOn: Bool, context: PanelContext) { model(isDemo: context.isDemo).follow(isOn: isOn, context: context) }

    class func settingsView(context: PanelContext) -> AnyView? { AnyView(SiteSettingsView(model: model(isDemo: context.isDemo))) }
}

final class GmailPanel: SitePanel {
    override class func model(isDemo: Bool) -> SiteModel { isDemo ? .gmailDemo : .gmail }
    /// Arrows still switch panels after a click on the tab; the first letter, or a click, goes to Gmail.
    override var isForWriting: Bool { false }
}

final class SlackPanel: SitePanel {
    override class func model(isDemo: Bool) -> SiteModel { isDemo ? .slackDemo : .slack }
}

/// Recent documents, sheets, slides and other files, which open in the tab.
final class DrivePanel: SitePanel {
    override class func model(isDemo: Bool) -> SiteModel { isDemo ? .driveDemo : .drive }
    override var isForWriting: Bool { false }
}

private struct SiteView: View {
    let model: SiteModel
    let overlay: OverlayState

    var body: some View {
        VStack(spacing: 0) {
            PanelHeader(title: model.site.name, overlay: overlay) { SiteControls(model: model) }
            SiteContent(model: model)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }
}

/// Waze: the traffic, and the ways there by car.
final class MapsPanel: SitePanel {
    override class func model(isDemo: Bool) -> SiteModel { isDemo ? .mapsDemo : .maps }
    override var isForWriting: Bool { false }
}

/// What a site has in the panel's header.
struct SiteControls: View {
    let model: SiteModel

    var body: some View {
        Group {
            if let host = model.host {
                Label(host, systemImage: "lock.fill").font(.callout).foregroundStyle(.secondary).lineLimit(1)
                    .help("This page is from \(host)")
            }
            Button { model.goBack() } label: { Image(systemName: "chevron.left") }
                .help("Back")
                .accessibilityLabel("Back")
            Button { model.reload() } label: { Image(systemName: "arrow.clockwise") }
                .help("Reload")
                .accessibilityLabel("Reload")
            Button { model.openOutside(model.site.start) } label: { Image(systemName: "safari") }
                .help("Open in Browser")
                .accessibilityLabel("Open in Browser")
        }
    }
}

/// The page, or why there is none.
struct SiteContent: View {
    let model: SiteModel

    var body: some View {
        VStack(spacing: 0) {
            if let notice = model.notice { PanelNoticeRow(text: notice) { model.notice = nil } }
            if model.isDemo { SiteDemoPage(model: model) } else { content }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    @ViewBuilder private var content: some View {
        switch model.phase {
        case .shown:
            if let page = model.page { WebPageView(page: page.stack).id(ObjectIdentifier(page)) }
        case .off:
            message("\(model.site.name) is not open", "Its page is loaded when you open it.") {
                Button("Open \(model.site.name)") { model.load() }.buttonStyle(.borderedProminent).disabled(model.isForgetting)
            }
        case .failed(let reason):
            message("\(model.site.name) could not be loaded", reason) {
                Button("Try Again") { model.reload() }.buttonStyle(.borderedProminent)
            }
        case .refused:
            message("\(model.site.name) doesn’t let you sign in here", "Google sometimes refuses sign-ins inside other apps. Your account is fine, and it still works in your browser." + (model.panel == .claude ? " You can also sign in with your email address here." : "")) {
                HStack(spacing: 10) {
                    Button("Open in Browser") { model.openOutside(model.site.start) }
                    Button("Try Again") { model.shutDown(); model.load() }.buttonStyle(.borderedProminent)
                }
            }
        }
    }

    private func message(_ title: String, _ text: String, @ViewBuilder controls: () -> some View) -> some View {
        VStack(spacing: 14) {
            Image(systemName: model.panel.symbolName).font(.system(size: 34)).foregroundStyle(.secondary).accessibilityHidden(true)
            Text(title).font(.title3.weight(.semibold))
            Text(text).foregroundStyle(.secondary).textSelection(.enabled).frame(maxWidth: 440).fixedSize(horizontal: false, vertical: true)
            controls()
        }
        .multilineTextAlignment(.center)
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// The page outlives this view: it goes on counting while nothing shows it.
struct WebPageView: NSViewRepresentable {
    let page: NSView

    func makeNSView(context: Context) -> PageHost { PageHost() }

    func updateNSView(_ host: PageHost, context: Context) { host.page = page }

    static func dismantleNSView(_ host: PageHost, coordinator: ()) { host.leave() }
}

/// Holds a page while it is on screen. SwiftUI may make the holder of a page's new place before it takes down the old one, or the
/// other way round (two tabs side by side becoming one, for instance), so the holder in a window takes the page whenever it doesn't
/// have it, and one that is taken down hands the page to another holder of it that is still shown.
@MainActor
final class PageHost: NSView {
    private static let all = NSHashTable<PageHost>.weakObjects()

    var page: NSView? {
        didSet { if page !== oldValue { take() } }
    }

    override init(frame: NSRect) {
        super.init(frame: frame)
        Self.all.add(self)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        take()
    }

    func leave() {
        Self.all.remove(self)
        guard let page, page.superview === self else { return }
        page.removeFromSuperview()
        Self.all.allObjects.first { $0.page === page && $0.window != nil }?.take()
    }

    private func take() {
        guard let page, window != nil, page.superview !== self else { return }
        page.frame = bounds
        page.autoresizingMask = [.width, .height]
        addSubview(page)
    }
}

/// Settings → Panels → Gmail, Slack, Drive, Maps, GitHub or Claude.
struct SiteSettingsView: View {
    @Bindable var model: SiteModel
    @State private var asksToForget = false

    var body: some View {
        Group {
            if model.hasUnread {
                Section {
                    Toggle("Count unread from the start", isOn: $model.countsFromStart)
                } footer: {
                    SettingsNote("Loads \(model.site.name) in the background when Underlay starts, once you have signed in. Off saves memory; the number on the tab then appears after you open it.")
                        .multilineTextAlignment(.leading)
                }
            }
            Section {
                Button("Sign Out and Delete Data…", role: .destructive) { asksToForget = true }.disabled(model.isForgetting)
            } footer: {
                let owner = switch model.panel {
                case .slack: "Slack"
                case .claude: "Anthropic"
                case .maps: "Waze"
                case .github: "GitHub"
                default: "Google"
                }
                SettingsNote("\(model.site.name) is \(owner)’s own web page. What you type there, your password included, goes to \(owner) and not to Underlay. Your sign-in is kept in macOS’s web storage for Underlay, on this Mac."
                    + (owner == "Google" ? " Gmail and Drive share it." : "")
                    + (model.panel == .maps ? " It also gets the place of this Mac, if you allow Underlay to see that." : ""))
                    .multilineTextAlignment(.leading)
            }
        }
        .disabled(model.isDemo)
        .alert("Sign out of \(model.site.name) in Underlay?", isPresented: $asksToForget) {
            Button("Sign Out", role: .destructive) { model.forget() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("What the page stored on this Mac is deleted. What is in your account stays as it is.\([.gmail, .drive].contains(model.panel) ? " This signs you out of Gmail and Drive, which share the sign-in." : "")")
        }
    }
}
