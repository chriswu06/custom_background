import AppKit
import UnderlayCore

/// The open tabs with their shells.
@MainActor @Observable
final class TerminalTabs {
    @MainActor @Observable
    final class Tab: Identifiable {
        let id: Int
        fileprivate(set) var session: TerminalSession
        /// Set if the shell ended before it could be used.
        fileprivate(set) var failure: TerminalExit?
        /// Names the tab in notices, also in those that stay behind in macOS when Underlay quits.
        @ObservationIgnored let noticeItem = UUID().uuidString
        @ObservationIgnored fileprivate var commands = CommandWatch()

        fileprivate init(id: Int, session: TerminalSession) {
            self.id = id
            self.session = session
        }
    }

    private(set) var list = TabList<Int>()
    /// Called when other terminals are open, or another one is selected.
    @ObservationIgnored var onChange: () -> Void = {}
    /// Called when a command that took long has ended.
    @ObservationIgnored var onCommandEnd: (Tab, _ program: String, Duration) -> Void = { _, _, _ in }

    private var tabs: [Int: Tab] = [:]
    @ObservationIgnored private var lastID = 0
    @ObservationIgnored private let home: String
    @ObservationIgnored private let command: () -> TerminalCommand
    /// Where the scripts for `code` are. Without them it is VS Code's own.
    @ObservationIgnored private let scripts: URL?
    @ObservationIgnored private let openCode: @MainActor @Sendable (CodeCommand.Request) -> Void
    @ObservationIgnored private let openLink: (URL) -> Void

    init(home: String, scripts: URL?, command: @escaping () -> TerminalCommand,
         openCode: @escaping @MainActor @Sendable (CodeCommand.Request) -> Void, openLink: @escaping (URL) -> Void) {
        self.scripts = scripts
        self.openCode = openCode
        self.home = home
        self.command = command
        self.openLink = openLink
        // Settings writes straight to the defaults. Tabs live as long as the app, or nearly.
        NotificationCenter.default.addObserver(forName: UserDefaults.didChangeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.applyPreferences() }
        }
    }

    var all: [Tab] { list.ids.compactMap { tabs[$0] } }
    var selected: Tab? { list.selected.flatMap { tabs[$0] } }

    func title(of tab: Tab) -> String {
        terminalTabTitle(title: tab.session.title, folder: tab.session.folder, home: home)
    }

    /// What is running in the tabs' foregrounds, shells not included.
    var runningPrograms: [String] { all.compactMap(\.session.runningProgram) }

    // MARK: Changes

    func open(focusing: Bool = true) {
        lastID += 1
        let tab = Tab(id: lastID, session: makeSession(id: lastID))
        tabs[tab.id] = tab
        list.add(tab.id)
        onChange()
        tab.session.start()
        if focusing { tab.session.focus() }
    }

    func select(_ tab: Tab) { move { $0.select(tab.id) } }

    /// Asks first if something is running in it.
    func close(_ tab: Tab) {
        if let program = tab.session.runningProgram,
           !Prompts.endWork(title: "Close this tab?", work: ["“\(program)” is still running."], button: "Close") { return }
        let isSelected = tab.id == list.selected
        // The shell may have ended meanwhile, and closed the tab with it.
        guard tabs[tab.id] != nil else { return }
        tab.session.terminate()
        remove(tab)
        if isSelected { selected?.session.focus() }
    }

    /// For a tab whose shell failed, or for the first tab if there is none.
    func startAgain() {
        guard let tab = selected else { return open() }
        guard tab.failure != nil else { return }
        tab.session = makeSession(id: tab.id)
        tab.failure = nil
        tab.commands = CommandWatch()
        onChange()
        tab.session.start()
        tab.session.focus()
    }

    func perform(_ key: TerminalKey) {
        switch key {
        case .newTab: open()
        case .closeTab: selected.map(close)
        case .previousTab: move { $0.step(-1) }
        case .nextTab: move { $0.step(1) }
        case .tab(let number): move { $0.select(number: number) }
        case .clear: selected?.session.clear()
        case .biggerText: setFontSize { $0 + 1 }
        case .smallerText: setFontSize { $0 - 1 }
        case .standardText: setFontSize { _ in TerminalPreferences.standard.fontSize }
        }
    }

    /// Returns when all the processes are gone, after a short moment at most.
    func endAll() {
        TerminalSession.endAll(all.map(\.session))
        all.forEach(remove)
    }

    // MARK: Private

    private func makeSession(id: Int) -> TerminalSession {
        let session: TerminalSession
        // Without the script the shell would not find the user's own files, so look each time.
        if let scripts, (try? CodeCommand.writeScripts(to: scripts)) != nil {
            let code = CodeCommand()
            session = TerminalSession(code.prepare(command(), scripts: scripts), code: code, openCode: openCode, openLink: openLink)
        } else {
            session = TerminalSession(command(), openLink: openLink)
        }
        session.onExit = { [weak self] in self?.shellEnded(id, $0) }
        session.onActivity = { [weak self] in self?.checkCommand(id) }
        return session
    }

    private func checkCommand(_ id: Int) {
        guard let tab = tabs[id], let (program, duration) = tab.commands.update(running: tab.session.runningProgram) else { return }
        onCommandEnd(tab, program, duration)
    }

    private func shellEnded(_ id: Int, _ exit: TerminalExit) {
        guard let tab = tabs[id] else { return }
        let hadFocus = tab.session.hasFocus
        if exit.isFailedStart {
            // What the shell said stays readable. Without the keyboard there, Return starts again.
            tab.failure = exit
            if hadFocus { tab.session.view.window?.makeFirstResponder(nil) }
        } else {
            remove(tab)
            if hadFocus { selected?.session.focus() }
        }
    }

    private func remove(_ tab: Tab) {
        tabs[tab.id] = nil
        list.close(tab.id)
        onChange()
    }

    private func move(_ change: (inout TabList<Int>) -> Void) {
        change(&list)
        onChange()
        if selected?.failure == nil { selected?.session.focus() }
    }

    private func setFontSize(_ change: (Double) -> Double) {
        let sizes = TerminalPreferences.fontSizes
        let size = change(TerminalPreferences().fontSize)
        UserDefaults.standard.set(min(max(size, sizes.lowerBound), sizes.upperBound), forKey: TerminalPreferences.Key.fontSize)
    }

    private func applyPreferences() {
        let preferences = TerminalPreferences()
        all.forEach { $0.session.preferences = preferences }
    }
}
