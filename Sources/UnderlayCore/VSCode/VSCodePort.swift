import Foundation

/// The server's port. A web page's storage belongs to its address, port included, so the editor would
/// lose its settings, sign-ins and unsaved files with every new one. It therefore keeps one port.
struct VSCodePort: Equatable {
    /// 0 lets macOS pick.
    let number: Int
    let isTemporary: Bool

    /// Below the ports macOS hands out by itself (from 49152), which any app may hold for a while.
    static let range = 32768...49151

    static func choose(saved: Int?, isFree: (Int) -> Bool = isFree, random: () -> Int = { .random(in: range) }) -> VSCodePort {
        if let saved, range.contains(saved) {
            return isFree(saved) ? .init(number: saved, isTemporary: false) : .init(number: 0, isTemporary: true)
        }
        for _ in 0..<20 {
            let port = random()
            if isFree(port) { return .init(number: port, isTemporary: false) }
        }
        return .init(number: 0, isTemporary: true)
    }

    /// Whether a server could listen on this port of 127.0.0.1 now.
    static func isFree(_ port: Int) -> Bool {
        let descriptor = socket(AF_INET, SOCK_STREAM, 0)
        guard descriptor >= 0 else { return false }
        defer { close(descriptor) }
        // As servers do, so that connections that just ended don't count.
        var yes: Int32 = 1
        setsockopt(descriptor, SOL_SOCKET, SO_REUSEADDR, &yes, socklen_t(MemoryLayout<Int32>.size))
        var address = sockaddr_in()
        address.sin_family = sa_family_t(AF_INET)
        address.sin_port = in_port_t(port).bigEndian
        address.sin_addr.s_addr = inet_addr("127.0.0.1")
        return withUnsafePointer(to: &address) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                bind(descriptor, $0, socklen_t(MemoryLayout<sockaddr_in>.size)) == 0
            }
        } && listen(descriptor, 1) == 0
    }
}
