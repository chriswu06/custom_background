import Darwin
import Foundation
import OwnResponsibility
import os

/// Another program, run by Underlay but without Underlay's permissions. Foundation's `Process` would pass them on: macOS then counts
/// whatever the program reads or controls as done by Underlay, and everything the program starts as well.
public final class ChildProgram: Sendable {
    public enum Exit: Equatable, Sendable {
        case code(Int32), signal(Int32)
    }

    private struct State {
        var id: pid_t = 0
        var exit: Exit?
        var onExit: (@Sendable () -> Void)?
    }

    private let tool: URL, arguments: [String], environment: [String: String], folder: URL?
    private let input: Pipe?, output: Pipe?, errors: Pipe?
    private let state = OSAllocatedUnfairLock(initialState: State())
    private let ended = DispatchGroup()

    /// What has no pipe is empty, or goes nowhere.
    public init(_ tool: URL, _ arguments: [String], environment: [String: String] = ProcessInfo.processInfo.environment, folder: URL? = nil,
                input: Pipe? = nil, output: Pipe? = nil, errors: Pipe? = nil) {
        (self.tool, self.arguments, self.environment, self.folder) = (tool, arguments, environment, folder)
        (self.input, self.output, self.errors) = (input, output, errors)
    }

    /// 0 before the start.
    public var id: pid_t { state.withLock(\.id) }
    public var isRunning: Bool { state.withLock { $0.id > 0 && $0.exit == nil } }
    /// Nil until it ended.
    public var exit: Exit? { state.withLock(\.exit) }

    /// Called once, on a thread of its own. Set it before `run()`.
    public var onExit: (@Sendable () -> Void)? {
        get { state.withLock(\.onExit) }
        set { state.withLock { $0.onExit = newValue } }
    }

    /// Once. Closes this program's copies of the ends that belong to the other one, so that the end of its output is noticed.
    public func run() throws {
        let id = try Self.spawn(tool.path(percentEncoded: false), arguments: arguments, environment: environment, folder: folder?.path(percentEncoded: false),
                                input: input?.fileHandleForReading.fileDescriptor, output: output?.fileHandleForWriting.fileDescriptor,
                                errors: errors?.fileHandleForWriting.fileDescriptor)
        try? input?.fileHandleForReading.close()
        try? output?.fileHandleForWriting.close()
        try? errors?.fileHandleForWriting.close()
        state.withLock { $0.id = id }
        ended.enter()
        Thread.detachNewThread { [self] in
            // Until it is fetched below, the id can't go to another process, and `signal` is safe.
            var info = siginfo_t()
            while waitid(P_PID, id_t(id), &info, WEXITED | WNOWAIT) == -1, errno == EINTR {}
            let onExit = state.withLock { state in
                var status: Int32 = 0
                while waitpid(id, &status, 0) == -1, errno == EINTR {}
                let signal = status & 0x7f
                state.exit = signal == 0 ? .code((status >> 8) & 0xff) : .signal(signal)
                defer { state.onExit = nil }
                return state.onExit
            }
            ended.leave()
            onExit?()
        }
    }

    public func waitUntilExit() { ended.wait() }

    public func terminate() { signal(SIGTERM) }

    /// Nothing happens if it has ended.
    public func signal(_ signal: Int32) {
        state.withLock { if $0.id > 0, $0.exit == nil { kill($0.id, signal) } }
    }

    /// The only place where Underlay starts other programs, next to the terminal, which SwiftTerm starts. `isSession` gives it a session and a process
    /// group of its own. Files without a number here are empty or go nowhere, and no other open file is passed on.
    static func spawn(_ path: String, arguments: [String], environment: [String: String], folder: String? = nil, isSession: Bool = false,
                      input: Int32? = nil, output: Int32? = nil, errors: Int32? = nil) throws -> pid_t {
        var files: posix_spawn_file_actions_t?
        posix_spawn_file_actions_init(&files)
        defer { posix_spawn_file_actions_destroy(&files) }
        for (number, file, mode) in [(STDIN_FILENO, input, O_RDONLY), (STDOUT_FILENO, output, O_WRONLY), (STDERR_FILENO, errors, O_WRONLY)] {
            if let file { posix_spawn_file_actions_adddup2(&files, file, number) } else { posix_spawn_file_actions_addopen(&files, number, "/dev/null", mode, 0) }
        }
        if let folder { posix_spawn_file_actions_addchdir_np(&files, folder) }

        var attributes: posix_spawnattr_t?
        posix_spawnattr_init(&attributes)
        defer { posix_spawnattr_destroy(&attributes) }
        var none = sigset_t(), all = sigset_t()
        sigemptyset(&none)
        sigfillset(&all)
        posix_spawnattr_setsigmask(&attributes, &none)
        posix_spawnattr_setsigdefault(&attributes, &all)
        posix_spawnattr_setflags(&attributes, Int16(POSIX_SPAWN_CLOEXEC_DEFAULT | POSIX_SPAWN_SETSIGMASK | POSIX_SPAWN_SETSIGDEF
                | (isSession ? POSIX_SPAWN_SETSID : 0)))
        let refusal = own_responsibility(&attributes)
        guard refusal == 0 else { throw POSIXError(.init(rawValue: refusal) ?? .ENOTSUP) }

        var argv = ([path] + arguments).map { strdup($0) } + [nil]
        var variables = environment.map { strdup("\($0)=\($1)") } + [nil]
        defer { (argv + variables).forEach { free($0) } }
        var id: pid_t = 0
        let result = posix_spawn(&id, path, &files, &attributes, &argv, &variables)
        guard result == 0 else { throw POSIXError(.init(rawValue: result) ?? .ENOENT) }
        return id
    }
}
