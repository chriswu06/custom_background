import AppKit
import SwiftUI
import UnderlayCore

/// The user's shell, in tabs.
final class TerminalPanel: PanelContent {
    static let isBuilt = true

    var view: NSView { root }

    private let context: PanelContext
    private let root = TerminalPanelView()
    private let tabs: TerminalTabs
    private let demoHome: URL?

    init(context: PanelContext) {
        self.context = context
        let demoHome = context.isDemo ? Self.makeDemoHome() : nil
        self.demoHome = demoHome
        let scripts = URL.applicationSupportDirectory.appending(path: "Underlay/Terminal", directoryHint: .isDirectory)
        tabs = TerminalTabs(home: demoHome?.path ?? UserAccount.current.home, scripts: demoHome == nil ? scripts : nil,
                            command: { demoHome.map(TerminalCommand.demoShell) ?? .loginShell() },
                            openCode: { request in
                                switch request {
                                case .show: context.showCode(nil)
                                case .open(let path): context.showCode(path)
                                }
                            },
                            openLink: { url in
                                if !context.isDemo { NSWorkspace.shared.open(url) }
                                context.showTranslucent()
                            })
        root.install(header: TerminalHeader(tabs: tabs, overlay: context.overlay), notice: TerminalNotice(tabs: tabs))
        root.onKey = { [weak self] in self?.handleKey($0) ?? false }
        tabs.onChange = { [weak self] in self?.showSelectedTab() }
        tabs.onCommandEnd = { [weak self] in self?.announce($0, $1, $2) }
    }

    private func announce(_ tab: TerminalTabs.Tab, _ program: String, _ duration: Duration) {
        let folder = tab.session.folder.map { ($0.path as NSString).abbreviatingWithTildeInPath }
        context.notify(Notice(id: "terminal/\(tab.noticeItem)", kind: .terminal, title: "“\(program)” finished",
                              body: ["After \(durationText(duration))", folder].compactMap(\.self).joined(separator: " · "),
                              date: .now, target: .panel(.terminal, item: tab.noticeItem)))
    }

    func reveal(_ item: String) {
        if let tab = tabs.all.first(where: { $0.noticeItem == item }) { tabs.select(tab) }
    }

    func isShowing(_ item: String) -> Bool { tabs.selected?.noticeItem == item }

    static func settingsView(context: PanelContext) -> AnyView? { AnyView(TerminalSettingsView()) }

    /// Return, while nothing is typed in.
    func focus() {
        if let tab = tabs.selected, tab.failure == nil { tab.session.focus() } else { tabs.startAgain() }
    }

    let isForWriting = true
    /// After that, only Return starts a new one.
    var takesLetters: Bool { tabs.selected?.failure == nil }

    func didShow() {
        // The shell should begin with the size it is going to have.
        root.superview?.layoutSubtreeIfNeeded()
        if tabs.list.ids.isEmpty { tabs.open(focusing: false) }
    }

    var runningWork: String? { terminalWork(running: tabs.runningPrograms) }

    func shutDown() {
        tabs.endAll()
        if let demoHome { try? FileManager.default.removeItem(at: demoHome) }
    }

    /// Arrives here from the host while nothing is typed in, and from the view otherwise.
    func handleKey(_ event: NSEvent) -> Bool {
        let modifiers = Shortcut.Modifiers(event.modifierFlags)
        // The second one is right on a keyboard without Latin letters.
        let typed = [event.charactersIgnoringModifiers, event.characters].compactMap(\.self)
        guard let key = typed.lazy.compactMap({ TerminalKey(characters: $0, modifiers: modifiers) }).first else { return false }
        tabs.perform(key)
        return true
    }

    private func showSelectedTab() {
        root.show(tabs.all.map(\.session.view), selected: tabs.selected?.session.view)
    }

    /// An empty folder for this run.
    private static func makeDemoHome() -> URL {
        let folder = FileManager.default.temporaryDirectory.appending(path: "Underlay-demo-\(UUID().uuidString)", directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        // Without links in the path the shell recognizes it as its home.
        guard let path = realpath(folder.path, nil) else { return folder }
        defer { free(path) }
        return URL(filePath: String(cString: path), directoryHint: .isDirectory)
    }
}

/// The header, and below it the terminals, of which one is visible.
private final class TerminalPanelView: NSView {
    var onKey: (NSEvent) -> Bool = { _ in false }

    private let terminals = NSView()

    func install(header: TerminalHeader, notice: TerminalNotice) {
        let header = NSHostingView(rootView: header)
        let notice = NSHostingView(rootView: notice)
        header.sizingOptions = []
        for view in [header, terminals] {
            view.translatesAutoresizingMaskIntoConstraints = false
            addSubview(view)
        }
        notice.translatesAutoresizingMaskIntoConstraints = false
        addSubview(notice)
        NSLayoutConstraint.activate([
            header.topAnchor.constraint(equalTo: topAnchor),
            header.leadingAnchor.constraint(equalTo: leadingAnchor),
            header.trailingAnchor.constraint(equalTo: trailingAnchor),
            header.heightAnchor.constraint(equalToConstant: PanelMetrics.headerHeight),
            terminals.topAnchor.constraint(equalTo: header.bottomAnchor),
            terminals.leadingAnchor.constraint(equalTo: leadingAnchor),
            terminals.trailingAnchor.constraint(equalTo: trailingAnchor),
            terminals.bottomAnchor.constraint(equalTo: bottomAnchor),
            notice.centerXAnchor.constraint(equalTo: terminals.centerXAnchor),
            notice.centerYAnchor.constraint(equalTo: terminals.centerYAnchor),
        ])
    }

    func show(_ views: [NSView], selected: NSView?) {
        for view in terminals.subviews where !views.contains(view) { view.removeFromSuperview() }
        for view in views {
            if view.superview == nil {
                view.frame = terminals.bounds
                view.autoresizingMask = [.width, .height]
                terminals.addSubview(view)
            }
            view.isHidden = view !== selected
        }
    }

    /// Keys with ⌘ come past here before the menu, which would close the window with ⌘W.
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        guard !isHiddenOrHasHiddenAncestor else { return false }
        return onKey(event) || super.performKeyEquivalent(with: event)
    }
}
