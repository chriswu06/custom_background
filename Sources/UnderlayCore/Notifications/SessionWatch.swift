import Foundation

/// Notices when a Claude Code session needs the user or is done, by comparing one list with the one before.
public struct SessionWatch {
    /// Shorter answers go to someone who is sitting in front of them.
    private static let threshold: TimeInterval = 30

    private struct Known {
        var state: ClaudeSession.State
        var workingSince: Date?
    }

    /// Nil before the first list, which holds nothing new.
    private var known: [String: Known]?

    public init() {}

    public mutating func update(_ sessions: [ClaudeSession], at now: Date) -> [Notice] {
        let before = known
        var after: [String: Known] = [:]
        var notices: [Notice] = []
        for session in sessions {
            let old = before?[session.id]
            let isWorking = session.state == .working
            after[session.id] = Known(state: session.state, workingSince: isWorking ? old?.workingSince ?? now : nil)
            guard before != nil, old?.state != session.state, let news = Self.news(session, since: old?.workingSince, now: now) else { continue }
            notices.append(Notice(id: "claude/\(session.id)", kind: .claude, title: "“\(session.name)” \(news)",
                                  body: session.folder?.lastPathComponent ?? "", date: now, target: .panel(.claude, item: session.id)))
        }
        known = after
        return notices
    }

    private static func news(_ session: ClaudeSession, since start: Date?, now: Date) -> String? {
        switch session.state {
        case .waiting: "needs you"
        case .failed: start == nil ? nil : "failed"
        case .idle, .finished: start.map { now.timeIntervalSince($0) >= threshold } == true ? "is done" : nil
        case .working: nil
        }
    }
}
