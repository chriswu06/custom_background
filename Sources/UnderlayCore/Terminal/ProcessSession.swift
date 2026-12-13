import Darwin
import Foundation

/// The processes started from one terminal: its first program and everything that came from it, unless
/// it left the terminal on purpose.
public struct ProcessSession: Equatable, Sendable {
    /// The process ID of the terminal's first program.
    public let id: pid_t

    public init(id: pid_t) { self.id = id }

    /// Empty for anything but a terminal started by this program.
    public var members: [pid_t] {
        guard id > 1, id != getsid(0) else { return [] }
        return Self.all().filter { getsid($0) == id && !RunningProcess(id: $0).hasEnded }
    }

    /// The process groups the user sees running: the first program's, and the one in the foreground.
    private var mainGroups: Set<pid_t> {
        var info = proc_bsdinfo()
        let size = Int32(MemoryLayout<proc_bsdinfo>.size)
        guard proc_pidinfo(id, PROC_PIDTBSDINFO, 1, &info, size) == size, info.e_tdev != UInt32.max,
              let foreground = pid_t(exactly: info.e_tpgid), foreground > 1 else { return [id] }
        return [id, foreground]
    }

    /// Asks every process group to end and waits up to `grace` for all together. Then it kills what is left
    /// of the main ones. A background job that ignores the request was told to go on, such as by `nohup`.
    public static func end(_ sessions: [ProcessSession], grace: Duration) {
        let main = sessions.reduce(into: Set<pid_t>()) { $0.formUnion($1.mainGroups) }
        guard sessions.signal(SIGHUP) else { return }
        // A stopped job can't react until it goes on.
        _ = sessions.signal(SIGCONT)
        let deadline = ContinuousClock.now + grace
        while ContinuousClock.now < deadline {
            if sessions.groups.isDisjoint(with: main) { return }
            usleep(20_000)
        }
        _ = sessions.signal(SIGKILL, only: main)
    }

    private static func all() -> [pid_t] {
        let expected = proc_listallpids(nil, 0)
        guard expected > 0 else { return [] }
        // Room for those that start meanwhile.
        var ids = [pid_t](repeating: 0, count: Int(expected) + 64)
        let count = proc_listallpids(&ids, Int32(ids.count * MemoryLayout<pid_t>.stride))
        return Array(ids.prefix(Int(max(count, 0))))
    }
}

private extension [ProcessSession] {
    /// Those that still have a running process.
    var groups: Set<pid_t> { Set(flatMap(\.members).map { getpgid($0) }).filter { $0 > 1 } }

    /// Whether there was anything to send it to.
    func signal(_ signal: Int32, only chosen: Set<pid_t>? = nil) -> Bool {
        let groups = chosen.map(groups.intersection) ?? groups
        groups.forEach { kill(-$0, signal) }
        return !groups.isEmpty
    }
}

/// What can be seen of another process of this user.
public struct RunningProcess: Equatable, Sendable {
    public let id: pid_t

    public init(id: pid_t) { self.id = id }

    /// Whether it is gone, or only waits for its parent to notice that it is.
    var hasEnded: Bool {
        var info = proc_bsdinfo()
        let size = Int32(MemoryLayout<proc_bsdinfo>.size)
        return proc_pidinfo(id, PROC_PIDTBSDINFO, 1, &info, size) != size || info.pbi_status == UInt32(SZOMB)
    }

    /// The folder it is in now.
    public var folder: URL? {
        var info = proc_vnodepathinfo()
        let size = Int32(MemoryLayout<proc_vnodepathinfo>.size)
        guard proc_pidinfo(id, PROC_PIDVNODEPATHINFO, 0, &info, size) == size else { return nil }
        let path = withUnsafeBytes(of: &info.pvi_cdir.vip_path) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
        return path.isEmpty ? nil : URL(filePath: path, directoryHint: .isDirectory)
    }

    /// What started it, or took it over since. Nil for the first process, or if it is gone.
    var parent: RunningProcess? {
        // Unlike the long form, this one also answers for other users' processes, such as `login` in Terminal.
        var info = proc_bsdshortinfo()
        let size = Int32(MemoryLayout<proc_bsdshortinfo>.size)
        guard proc_pidinfo(id, PROC_PIDT_SHORTBSDINFO, 0, &info, size) == size, info.pbsi_ppid > 0 else { return nil }
        return RunningProcess(id: pid_t(info.pbsi_ppid))
    }

    /// Whether it is this process, or was started by it or one of its children.
    public func belongs(to other: pid_t) -> Bool {
        var process: RunningProcess? = self
        for _ in 0..<64 {
            guard let current = process else { return false }
            if current.id == other { return true }
            process = current.parent
        }
        return false
    }

    public var name: String? {
        var buffer = [UInt8](repeating: 0, count: 256)
        let length = proc_name(id, &buffer, UInt32(buffer.count))
        return length > 0 ? String(decoding: buffer.prefix(Int(length)), as: UTF8.self) : nil
    }
}
