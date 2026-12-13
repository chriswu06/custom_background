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

    /// Asks every process group to end, waits up to `grace` for all together, then kills what is left.
    public static func end(_ sessions: [ProcessSession], grace: Duration) {
        guard sessions.signal(SIGHUP) else { return }
        // A stopped job can't react until it goes on.
        _ = sessions.signal(SIGCONT)
        let deadline = ContinuousClock.now + grace
        while ContinuousClock.now < deadline {
            if sessions.allSatisfy(\.members.isEmpty) { return }
            usleep(20_000)
        }
        _ = sessions.signal(SIGKILL)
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
    /// Whether there was anything to send it to.
    func signal(_ signal: Int32) -> Bool {
        let groups = Set(flatMap(\.members).map { getpgid($0) }).filter { $0 > 1 }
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

    public var name: String? {
        var buffer = [UInt8](repeating: 0, count: 256)
        let length = proc_name(id, &buffer, UInt32(buffer.count))
        return length > 0 ? String(decoding: buffer.prefix(Int(length)), as: UTF8.self) : nil
    }
}
