import Foundation

/// A Claude Code session as `claude agents --json` lists it.
public struct ClaudeSession: Identifiable, Equatable, Sendable {
    /// In the order they are listed: what needs the user comes first.
    public enum State: Int, Comparable, Sendable {
        case waiting, working, idle, failed, finished

        public static func < (a: State, b: State) -> Bool { a.rawValue < b.rawValue }

        public var title: String {
            switch self {
            case .waiting: "Waiting for you"
            case .working: "Working"
            case .idle: "Idle"
            case .failed: "Failed"
            case .finished: "Finished"
            }
        }
    }

    /// How the user gets into it.
    public enum Opening: Equatable, Sendable {
        case attach(String)
        case resume(String)
        /// It runs in a window of another program.
        case elsewhere
    }

    public let id: String
    /// The short ID that `attach` and `stop` take.
    public let shortID: String?
    public let sessionID: String?
    public let name: String
    public let folder: URL?
    public let isBackground: Bool
    /// Nil once it has ended.
    public let processID: pid_t?
    public var isRunning: Bool { processID != nil }
    public let state: State
    public let startedAt: Date?

    /// Throws only if this is no list at all. An entry with missing or unknown fields is still shown.
    public static func list(from data: Data) throws -> [ClaudeSession] {
        guard let entries = try JSONSerialization.jsonObject(with: data) as? [Any] else { throw CocoaError(.coderReadCorrupt) }
        var seen = Set<String>()
        return entries.compactMap { ($0 as? [String: Any]).flatMap(ClaudeSession.init) }
            .filter { seen.insert($0.id).inserted }
            .sorted { ($0.state, $1.startedAt ?? .distantPast, $0.id) < ($1.state, $0.startedAt ?? .distantPast, $1.id) }
    }

    private init?(_ entry: [String: Any]) {
        shortID = (entry["id"] as? String).flatMap(UnderlayCore.sessionID)
        sessionID = (entry["sessionId"] as? String).flatMap(UnderlayCore.sessionID)
        let process = entry["pid"] as? Int
        guard let id = sessionID ?? shortID ?? process.map(String.init) else { return nil }
        self.id = id
        folder = (entry["cwd"] as? String).flatMap { $0.hasPrefix("/") ? URL(filePath: $0, directoryHint: .isDirectory) : nil }
        name = (entry["name"] as? String).flatMap(shortTitle) ?? folder?.lastPathComponent ?? "Session"
        isBackground = entry["kind"] as? String == "background"
        processID = process.flatMap(pid_t.init(exactly:))
        state = Self.state(entry["state"] as? String, status: entry["status"] as? String, isRunning: process != nil)
        startedAt = (entry["startedAt"] as? Double).map { Date(timeIntervalSince1970: $0 / 1000) }
    }

    private static func state(_ state: String?, status: String?, isRunning: Bool) -> State {
        switch (state, status) {
        case ("blocked", _), (_, "waiting"): .waiting
        case ("failed", _): .failed
        case ("done", _), ("stopped", _): .finished
        case ("working", _), (_, "busy"): .working
        default: isRunning ? .idle : .finished
        }
    }

    public var opening: Opening {
        guard isBackground else { return isRunning ? .elsewhere : sessionID.map(Opening.resume) ?? .elsewhere }
        let isOver = !isRunning && (state == .finished || state == .failed)
        if isOver, let sessionID { return .resume(sessionID) }
        return shortID.map(Opening.attach) ?? sessionID.map(Opening.resume) ?? .elsewhere
    }

    /// Whether there is something to stop.
    public var canStop: Bool { isBackground && shortID != nil && (isRunning || state < .idle) }
}
