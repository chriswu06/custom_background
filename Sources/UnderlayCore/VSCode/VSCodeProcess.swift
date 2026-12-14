import Foundation

/// A program in a session, and so a process group, of its own. VS Code's server is a chain of five
/// or more processes; ending the group ends them all, also while they are still starting.
@MainActor
final class VSCodeProcess {
    /// Also the id of its group.
    let id: pid_t
    private let output: Int32
    private let reader: any DispatchSourceRead
    private let watcher: any DispatchSourceProcess
    private let onOutput: (Data) -> Void
    private let onExit: () -> Void
    private var isEnded = false

    /// `onExit` is called once if it ends by itself, after the last output, and not after `stop()`.
    init(command: URL, arguments: [String], environment: [String: String],
         onOutput: @escaping (Data) -> Void, onExit: @escaping () -> Void) throws {
        var pipe: [Int32] = [0, 0]
        guard Darwin.pipe(&pipe) == 0 else { throw POSIXError(.init(rawValue: errno) ?? .EMFILE) }
        pipe.forEach { _ = fcntl($0, F_SETFD, FD_CLOEXEC) }
        defer { close(pipe[1]) }
        do {
            id = try ChildProgram.spawn(command.path(percentEncoded: false), arguments: arguments, environment: environment, isSession: true,
                                        output: pipe[1], errors: pipe[1])
        } catch {
            close(pipe[0])
            throw error
        }
        output = pipe[0]
        _ = fcntl(output, F_SETFL, O_NONBLOCK)
        self.onOutput = onOutput
        self.onExit = onExit
        reader = DispatchSource.makeReadSource(fileDescriptor: output, queue: .main)
        watcher = DispatchSource.makeProcessSource(identifier: id, eventMask: .exit, queue: .main)
        let descriptor = output
        reader.setEventHandler { [weak self] in MainActor.assumeIsolated { self?.read() } }
        reader.setCancelHandler { close(descriptor) }
        watcher.setEventHandler { [weak self] in MainActor.assumeIsolated { self?.exited() } }
        reader.activate()
        watcher.activate()
    }

    private func read() {
        var buffer = [UInt8](repeating: 0, count: 16_384)
        while true {
            let count = Darwin.read(output, &buffer, buffer.count)
            if count > 0 { onOutput(Data(buffer[0..<count])) }
            if count == 0 { reader.cancel() }
            if count <= 0 { return }
        }
    }

    private func exited() {
        guard !isEnded else { return }
        if !reader.isCancelled { read() }
        finish(grace: 1)
        onExit()
    }

    /// Ends the program and all it started. Waits for that, up to `grace` seconds before it kills.
    func stop(grace: TimeInterval = 1) {
        guard !isEnded else { return }
        finish(grace: grace)
    }

    private func finish(grace: TimeInterval) {
        isEnded = true
        Self.end(group: id, grace: grace)
        // Only now, because until then the id, and with it the group's, can't go to another process.
        var status: Int32 = 0
        while waitpid(id, &status, 0) == -1, errno == EINTR {}
        watcher.cancel()
        if !reader.isCancelled { reader.cancel() }
    }

    nonisolated static func end(group: pid_t, grace: TimeInterval = 1) {
        guard group > 1, kill(-group, SIGTERM) == 0 else { return }
        let deadline = Date(timeIntervalSinceNow: grace)
        // Signal 0 asks whether anything but ended processes is left.
        while kill(-group, 0) == 0 {
            if Date() > deadline {
                kill(-group, SIGKILL)
                return
            }
            usleep(5_000)
        }
    }
}
