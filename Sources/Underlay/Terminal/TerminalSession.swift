import AppKit
import os
import SwiftTerm
import UnderlayCore

/// A program in a terminal, and the view that shows it. It runs until it ends or is told to, whether or
/// not the view is on screen. Letting go of the session ends the program too.
@MainActor @Observable
final class TerminalSession: Identifiable {
    /// The terminal with its background. Give it any size; the program is told.
    var view: NSView { surface }

    /// What the program calls its window, if it does. It is the program's text: show it, don't act on it.
    private(set) var title: String?
    /// The folder the first program is in, kept up to date while there is output.
    private(set) var folder: URL?
    private(set) var isRunning = false

    /// The program ended by itself. What it left in the background may go on, as usual. Not called after `terminate()` or `endAll`.
    @ObservationIgnored var onExit: ((TerminalExit) -> Void)?

    /// Called a moment after there was output. What is running may have changed.
    @ObservationIgnored var onActivity: (() -> Void)?

    /// Text size and the like. A change applies at once.
    @ObservationIgnored var preferences: TerminalPreferences {
        didSet { if preferences != oldValue { surface.apply(preferences, replacing: oldValue) } }
    }

    @ObservationIgnored private let command: TerminalCommand
    @ObservationIgnored private let surface: TerminalSurface
    @ObservationIgnored private let events = TerminalEvents()
    @ObservationIgnored private var started = ContinuousClock.now
    @ObservationIgnored private var hadInput = false
    /// Ends with the session.
    @ObservationIgnored private var codeMessages: TerminalOscObservation?
    /// Known from the start of the program until its end has been noticed.
    @ObservationIgnored private var processes: ProcessSession?

    /// `openLink` gets the web address of a link the user ⌘-clicked. `code` and `openCode` belong to a command that was
    /// prepared with it. Nothing runs before `start()`.
    init(_ command: TerminalCommand, preferences: TerminalPreferences = TerminalPreferences(), code: CodeCommand? = nil,
         openCode: @escaping @MainActor @Sendable (CodeCommand.Request) -> Void = { _ in }, openLink: @escaping (URL) -> Void) {
        self.command = command
        self.preferences = preferences
        folder = command.folder
        surface = TerminalSurface(preferences: preferences)
        events.terminal = surface.terminal
        events.openLink = openLink
        events.onTitle = { [weak self] in self?.title = $0 }
        surface.terminal.terminalDelegate = events
        if let code {
            codeMessages = surface.terminal.observeOscEvents(codes: [CodeCommand.messageNumber]) { event in
                guard let request = code.request(in: event.payload[...]) else { return }
                Task { @MainActor in openCode(request) }
            }
        }
        surface.terminal.onExit = { [weak self] in self?.ended(code: $0) }
        surface.terminal.onInput = { [weak self] in self?.hadInput = true }
        surface.terminal.setProcessOutputHandler(OutputWatch { [weak self] in
            self?.refreshFolder()
            self?.onActivity?()
        }.batch)
    }

    deinit {
        if let processes { Self.end(processes) }
        Task { @MainActor [surface] in surface.terminal.updateUiClosed() }
    }

    /// Starts the program, once. Show the view first, so that the program begins with the right size.
    func start() {
        guard processes == nil, !isRunning else { return }
        started = .now
        surface.terminal.startProcess(
            executable: command.executable.path, args: command.arguments,
            environment: command.environment.map { "\($0.key)=\($0.value)" }, execName: command.argumentZero,
            currentDirectory: command.folder.path)
        let id = surface.terminal.process.shellPid
        guard id > 0 else { return } // `onExit` follows
        processes = ProcessSession(id: id)
        isRunning = true
    }

    /// Gives the terminal the keyboard.
    func focus() { surface.window?.makeFirstResponder(surface.terminal) }

    var hasFocus: Bool { surface.terminal.isFirstResponder }

    /// The program in the foreground if it is another than the one this session started: in a shell, the
    /// command that is running. Asks the system each time, so it can't be observed.
    var runningProgram: String? {
        guard let processes, isRunning,
              case .success(let primary?) = surface.terminal.process.duplicatePrimaryDescriptor() else { return nil }
        defer { close(primary) }
        let group = tcgetpgrp(primary)
        guard group > 0, group != processes.id else { return nil }
        // The first process of a pipeline may be gone before the others.
        let process = RunningProcess(id: group).name != nil ? group : processes.members.first { getpgid($0) == group }
        return process.flatMap { RunningProcess(id: $0).name }
    }

    /// Empties the terminal down to the line with the cursor. A full-screen program is left alone.
    func clear() {
        let terminal = surface.terminal
        guard let state = terminal.terminalInputStateSnapshot(), !state.isAlternateBuffer else { return }
        let row = terminal.terminalStateSnapshot().cursor.row
        // Scrolls the line up to the top, keeps the cursor in it, and forgets what scrolled away.
        if row > 0 { terminal.feed(text: "\u{1b}[\(row)S\u{1b}[\(row)A") }
        terminal.clearScrollback()
    }

    /// Ends everything running in the terminal, without waiting for it.
    func terminate() {
        guard let processes else { return }
        forget()
        Self.end(processes)
    }

    /// Ends everything running in these terminals before it returns, for when Underlay quits. It waits a
    /// short moment at most.
    static func endAll(_ sessions: [TerminalSession]) {
        let processes = sessions.compactMap(\.processes)
        sessions.forEach { $0.forget() }
        ProcessSession.end(processes, grace: .milliseconds(500))
    }

    nonisolated private static func end(_ processes: ProcessSession) {
        DispatchQueue.global(qos: .userInitiated).async { ProcessSession.end([processes], grace: .seconds(1)) }
    }

    private func forget() {
        processes = nil
        isRunning = false
        onExit = nil
        onActivity = nil
    }

    private func ended(code: Int32?) {
        let exit = TerminalExit(code: code, duration: started.duration(to: .now), hadInput: hadInput)
        processes = nil
        isRunning = false
        onExit?(exit)
    }

    private func refreshFolder() {
        guard let processes, let current = RunningProcess(id: processes.id).folder, current != folder else { return }
        folder = current
    }
}

/// Calls back on the main thread a moment after output, and once for a whole burst of it.
private final class OutputWatch: Sendable {
    private let isWaiting = OSAllocatedUnfairLock(initialState: false)
    private let changed: @MainActor @Sendable () -> Void

    init(_ changed: @escaping @MainActor @Sendable () -> Void) { self.changed = changed }

    /// Called on the terminal's own thread for every piece of output, so it has to be quick.
    var batch: @Sendable () -> Void {
        { [self] in
            let wasWaiting = isWaiting.withLock { waiting in
                defer { waiting = true }
                return waiting
            }
            guard !wasWaiting else { return }
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(300))
                isWaiting.withLock { $0 = false }
                changed()
            }
        }
    }
}

/// What the terminal reports. Programs can ask a terminal for a lot through escape sequences; whatever
/// is missing here is refused. That includes reading and writing the clipboard, and notifications.
@MainActor
private final class TerminalEvents: TerminalViewDelegate {
    weak var terminal: LocalProcessTerminalView?
    var openLink: (URL) -> Void = { _ in }
    var onTitle: (String?) -> Void = { _ in }

    func sizeChanged(source: TerminalView, newCols: Int, newRows: Int) {
        terminal?.sizeChanged(source: source, newCols: newCols, newRows: newRows)
    }

    func send(source: TerminalView, data: ArraySlice<UInt8>) { terminal?.send(source: source, data: data) }

    func setTerminalTitle(source: TerminalView, title: String) { onTitle(shortTitle(title)) }

    func requestOpenLink(source: TerminalView, request: TerminalLinkRequest) {
        if let url = webLink(request.link) { openLink(url) }
    }

    func clipboardCopy(source: TerminalView, content: Data) {}
    func clipboardRead(source: TerminalView) -> Data? { nil }
    func notification(source: TerminalView, title: String, body: String) {}
    func hostCurrentDirectoryUpdate(source: TerminalView, directory: String?) {}
    func scrolled(source: TerminalView, position: Double) {}
    func rangeChanged(source: TerminalView, startY: Int, endY: Int) {}
}
