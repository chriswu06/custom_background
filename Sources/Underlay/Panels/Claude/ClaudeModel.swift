import AppKit
import UnderlayCore

/// What the panel shows and does.
@MainActor @Observable
final class ClaudeModel {
    enum Part: String, CaseIterable, Identifiable {
        case chat = "Chat", sessions = "Sessions", duet = "Duet"
        var id: Self { self }
    }

    let overlay: OverlayState
    let chat: ClaudeChat
    let list: ClaudeSessionList
    /// Claude Duet, which is a web page with a sign-in of its own.
    let duet: SiteModel
    var part: Part {
        didSet {
            memory.showsDuet = part == .duet
            updatePolling()
            if part == .duet, isOnScreen { duet.load() }
        }
    }
    /// Nil while Claude Code isn't installed.
    private(set) var command: ClaudeCommand?
    /// Nothing can be done here. Sessions that are still open stay within reach.
    var isMissing: Bool { command == nil && terminals.isEmpty }
    /// The sessions in terminals of Underlay's own, in the order they were opened.
    private(set) var terminals: [SessionTerminal] = []
    /// The terminal on screen, or nil for the list.
    private(set) var shownTerminal: SessionTerminal.ID? { didSet { updatePolling() } }
    private(set) var recentFolders: [URL]

    /// Where the chat runs. Empty, so that no project's instructions or settings belong to it.
    static func chatFolder(in folder: URL = ClientConfigStore.defaultDirectory) -> URL {
        folder.appending(path: "Chat", directoryHint: .isDirectory)
    }

    @ObservationIgnored weak var input: NSTextView?
    @ObservationIgnored private let context: PanelContext
    @ObservationIgnored private let memory: ClaudeMemory
    @ObservationIgnored private let find: @MainActor () -> ClaudeCommand?
    @ObservationIgnored private let chosenCommand: Box<ClaudeCommand>
    @ObservationIgnored private var isOnScreen = false

    /// What the closures of the chat and the list need before `self` exists.
    @MainActor private final class Box<Value> {
        var value: Value?
    }

    init(context: PanelContext) {
        self.context = context
        overlay = context.overlay
        duet = context.isDemo ? .duetDemo : .duet
        duet.context = context
        let folder: URL
        if context.isDemo {
            folder = FileManager.default.temporaryDirectory.appending(path: "Underlay-demo-claude", directoryHint: .isDirectory)
            let demo = ClaudeDemo(folder: folder)
            (memory, find) = (demo.memory, demo.find)
        } else {
            folder = ClientConfigStore.defaultDirectory
            (memory, find) = (ClaudeMemory(.standard), ClaudeCommand.find)
        }
        part = memory.showsDuet ? .duet : .chat
        let chatFolder = Self.chatFolder(in: folder)
        let box = Box<ClaudeCommand>()
        chosenCommand = box
        recentFolders = memory.folders
        chat = ClaudeChat(memory: memory) { model, session in
            guard let command = box.value else { throw CocoaError(.fileNoSuchFile) }
            try FileManager.default.createDirectory(at: chatFolder, withIntermediateDirectories: true)
            return try ChatProcess(executable: command.executable, arguments: ClaudeCommand.chat(model: model, resuming: session),
                                   environment: command.environment, folder: chatFolder)
        }
        list = ClaudeSessionList(hiding: chatFolder) { arguments in
            guard let command = await box.value else { throw CocoaError(.fileNoSuchFile) }
            return try await ToolRun.output(of: command.executable, arguments, environment: command.environment,
                                            folder: .homeDirectory)
        }
    }

    // MARK: The panel

    func didShow() {
        isOnScreen = true
        // It may have been installed, moved or removed since.
        command = find()
        chosenCommand.value = command
        let preferences = TerminalPreferences()
        terminals.forEach { $0.terminal.preferences = preferences }
        updatePolling()
        if part == .duet { duet.load() }
    }

    func didHide() {
        isOnScreen = false
        updatePolling()
    }

    func focus() {
        switch part {
        case .chat: if let input { input.window?.makeFirstResponder(input) }
        case .sessions: terminal(shownTerminal)?.terminal.focus()
        case .duet: if let page = duet.page?.webView ?? duet.demoView { page.window?.makeFirstResponder(page) }
        }
    }

    /// Attached ones go on without Underlay, so nothing of them is lost.
    var runningWork: String? {
        let count = terminals.count { $0.terminal.isRunning && !$0.isAttached }
        return switch count {
        case 0: nil
        case 1: "1 Claude session is still open."
        default: "\(count) Claude sessions are still open."
        }
    }

    func shutDown() {
        isOnScreen = false
        updatePolling()
        chat.shutDown()
        duet.shutDown()
        TerminalSession.endAll(terminals.map(\.terminal))
        terminals = []
    }

    func openLink(_ url: URL) {
        // An answer can repeat a link from a web page or a file.
        guard url.isSafeLink else { return }
        if !context.isDemo { NSWorkspace.shared.open(url) }
        // In Front the panel would cover the browser.
        context.showTranslucent()
    }

    private func updatePolling() {
        if isOnScreen, part == .sessions, shownTerminal == nil, command != nil { list.startPolling() } else { list.stopPolling() }
    }

    // MARK: Sessions

    /// Where a new session can start without asking: folders used before, then those of the listed sessions.
    var offeredFolders: [URL] {
        var seen = Set<String>()
        return (recentFolders + (list.sessions ?? []).compactMap(\.folder))
            .filter { seen.insert($0.standardizedFileURL.path).inserted && Self.exists($0) }
    }

    func chooseFolder() {
        guard !context.isDemo else { return startSession(in: offeredFolders.first ?? .temporaryDirectory) }
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.message = "Choose the folder Claude Code works in."
        panel.prompt = "Start Session"
        panel.directoryURL = recentFolders.first?.deletingLastPathComponent()
        panel.level = .modalPanel
        NSApp.activate()
        if panel.runModal() == .OK, let folder = panel.url { startSession(in: folder) }
    }

    func startSession(in folder: URL) {
        memory.remember(folder: folder)
        recentFolders = memory.folders
        let id = UUID().uuidString.lowercased()
        open(ClaudeCommand.new(id), name: nil, folder: folder, session: id, isAttached: false)
    }

    /// The terminal here that this session is open in, if any.
    func terminal(for session: ClaudeSession) -> SessionTerminal? {
        terminals.first { $0.sessionID == session.sessionID && $0.sessionID != nil }
    }

    func open(_ session: ClaudeSession) {
        if let terminal = terminal(for: session) { return show(terminal.id) }
        // Claude Code finds a conversation by its ID from anywhere, so a folder that is gone is no obstacle.
        let folder = session.folder.flatMap { Self.exists($0) ? $0 : nil } ?? .homeDirectory
        switch session.opening {
        case .attach(let id):
            open(ClaudeCommand.attach(id), name: session.name, folder: folder, session: session.sessionID, isAttached: true)
        case .resume(let id):
            open(ClaudeCommand.resume(id), name: session.name, folder: folder, session: id, isAttached: false)
        case .elsewhere: break
        }
    }

    /// After a click on a notice: its terminal if it is open here, or else the list, which tells where it runs.
    func reveal(session id: ClaudeSession.ID) {
        part = .sessions
        show(terminals.first { $0.sessionID == id }?.id)
    }

    func isShowing(session id: ClaudeSession.ID) -> Bool {
        part == .sessions && terminal(shownTerminal)?.sessionID == id
    }

    func stop(_ session: ClaudeSession) {
        guard Prompts.endWork(title: "Stop “\(session.name)”?",
                              work: ["It ends what it is doing. Claude Code keeps its conversation, so you can open it again."],
                              button: "Stop") else { return }
        Task { await list.stop(session) }
    }

    // MARK: Terminals

    func terminal(_ id: SessionTerminal.ID?) -> SessionTerminal? { terminals.first { $0.id == id } }

    func show(_ id: SessionTerminal.ID?) {
        // Once its view is on screen. It already is if its tab was clicked again.
        if id == shownTerminal { terminal(id)?.terminal.focus() } else { terminal(id)?.wantsFocus = true }
        shownTerminal = id
    }

    func close(_ terminal: SessionTerminal) {
        if terminal.terminal.isRunning, !terminal.isAttached {
            guard Prompts.endWork(title: "Close “\(terminal.title)”?",
                                  work: ["The session ends. Claude Code keeps its conversation."], button: "Close") else { return }
        }
        terminal.terminal.terminate()
        remove(terminal)
    }

    private func open(_ arguments: [String], name: String?, folder: URL, session: String?, isAttached: Bool) {
        guard let command else { return }
        let terminal = TerminalSession(
            TerminalCommand(executable: command.executable, arguments: arguments, environment: command.environment, folder: folder),
            openLink: { [weak self] in self?.openLink($0) })
        let opened = SessionTerminal(terminal: terminal, name: name, folder: folder, sessionID: session, isAttached: isAttached)
        terminal.onExit = { [weak self, weak opened] exit in
            guard let self, let opened else { return }
            // Ended on purpose. Otherwise what it said last should stay readable.
            if exit.code == 0 { remove(opened) } else { opened.exit = exit }
        }
        terminals.append(opened)
        show(opened.id)
    }

    private func remove(_ terminal: SessionTerminal) {
        terminals.removeAll { $0.id == terminal.id }
        if shownTerminal == terminal.id { shownTerminal = nil }
    }

    private static func exists(_ folder: URL) -> Bool {
        (try? folder.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true
    }
}

/// A Claude Code session in a terminal of Underlay's own.
@MainActor @Observable
final class SessionTerminal: Identifiable {
    let terminal: TerminalSession
    let folder: URL
    let sessionID: String?
    /// It is only a window onto a session that runs in the background anyway.
    let isAttached: Bool
    /// How it failed.
    var exit: TerminalExit?
    /// Its view takes the keyboard when it comes on screen.
    @ObservationIgnored var wantsFocus = false
    private let name: String?
    @ObservationIgnored private var isStarted = false

    init(terminal: TerminalSession, name: String?, folder: URL, sessionID: String?, isAttached: Bool) {
        self.terminal = terminal
        self.name = name
        self.folder = folder
        self.sessionID = sessionID
        self.isAttached = isAttached
    }

    /// Only the first time: coming back to one that ended must not run it again.
    func start() {
        guard !isStarted else { return }
        isStarted = true
        terminal.start()
    }

    var title: String { name ?? sessionTabTitle(terminal.title) ?? folder.lastPathComponent }
}

/// Demo mode: a command that only pretends, in a folder for temporary files.
@MainActor
private struct ClaudeDemo {
    let memory = ClaudeMemory(nil)
    let find: @MainActor () -> ClaudeCommand?

    init(folder: URL) {
        try? FileManager.default.removeItem(at: folder)
        for name in ["recipes", "website"] {
            let project = folder.appending(path: name, directoryHint: .isDirectory)
            try? FileManager.default.createDirectory(at: project, withIntermediateDirectories: true)
            memory.remember(folder: project)
        }
        memory.lastChat = "00000000-0000-4000-8000-0000000000aa"
        let command = try? DemoClaude.install(in: folder)
        find = { command.flatMap { FileManager.default.isExecutableFile(atPath: $0.executable.path) ? $0 : nil } }
    }
}
