import Foundation

/// What macOS knows about the running processes.
enum VSCodeProcessTable {
    struct Entry: Equatable {
        let id, parent, group: pid_t
        /// The terminal it runs in, if any, and the process group that has that terminal's keyboard.
        let terminal: Int32?
        let foreground: pid_t
        let name: String
        /// In microseconds since 1970. Tells a process from a later one with the same id.
        let started: Int64
    }

    static func all() -> [Entry] { entries([CTL_KERN, KERN_PROC, KERN_PROC_ALL]) }

    static func entry(_ id: pid_t) -> Entry? { entries([CTL_KERN, KERN_PROC, KERN_PROC_PID, id]).first }

    private static func entries(_ name: [Int32]) -> [Entry] {
        var name = name
        var size = 0
        guard sysctl(&name, u_int(name.count), nil, &size, nil, 0) == 0 else { return [] }
        let stride = MemoryLayout<kinfo_proc>.stride
        // Room for those that start in between.
        var list = [kinfo_proc](repeating: kinfo_proc(), count: size / stride + 32)
        size = list.count * stride
        guard sysctl(&name, u_int(name.count), &list, &size, nil, 0) == 0 else { return [] }
        return list.prefix(size / stride).filter { $0.kp_proc.p_pid > 0 && $0.kp_proc.p_stat != SZOMB }.map(Entry.init)
    }

    /// The arguments `id` was started with; empty for other users' processes.
    static func arguments(of id: pid_t) -> [String] {
        var name = [CTL_KERN, KERN_PROCARGS2, id]
        var size = 0
        guard sysctl(&name, 3, nil, &size, nil, 0) == 0, size > 4 else { return [] }
        var bytes = [UInt8](repeating: 0, count: size)
        guard sysctl(&name, 3, &bytes, &size, nil, 0) == 0, size > 4 else { return [] }
        // The number of arguments, the program's path, zeros, then the arguments and the environment.
        let count = bytes.withUnsafeBytes { Int($0.loadUnaligned(as: Int32.self)) }
        let afterPath = bytes[4..<size].drop { $0 != 0 }.drop { $0 == 0 }
        return afterPath.split(separator: 0, maxSplits: count, omittingEmptySubsequences: false).prefix(count)
            .map { String(decoding: $0, as: UTF8.self) }
    }

    /// Whether a terminal opened by `root`, or by something it started, is doing more than waiting
    /// for the next command.
    static func hasRunningCommand(below root: pid_t, in table: [Entry]) -> Bool {
        let children = Dictionary(grouping: table, by: \.parent)
        var queue = [root], seen = Set<pid_t>()
        while let id = queue.popLast() {
            guard seen.insert(id).inserted else { continue }
            for child in children[id] ?? [] {
                queue.append(child.id)
                // The first process of a terminal leads its own group.
                guard child.terminal != nil, child.id == child.group,
                      table.first(where: { $0.id == id })?.terminal != child.terminal else { continue }
                let isShell = ["sh", "bash", "zsh", "fish", "dash", "ksh", "tcsh", "csh", "nu", "pwsh"].contains(child.name)
                let hasCompany = table.contains { $0.group == child.group && $0.id != child.id }
                if !isShell || child.foreground != child.group || hasCompany { return true }
            }
        }
        return false
    }
}

private extension VSCodeProcessTable.Entry {
    init(_ info: kinfo_proc) {
        id = info.kp_proc.p_pid
        parent = info.kp_eproc.e_ppid
        group = info.kp_eproc.e_pgid
        terminal = info.kp_eproc.e_tdev == -1 ? nil : info.kp_eproc.e_tdev
        foreground = info.kp_eproc.e_tpgid
        name = withUnsafeBytes(of: info.kp_proc.p_comm) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
        let start = info.kp_proc.p_un.__p_starttime
        started = Int64(start.tv_sec) * 1_000_000 + Int64(start.tv_usec)
    }
}
