import Foundation
import Observation

/// Announces each new text once. Nothing from before it started, nothing muted, and nothing already read elsewhere.
@MainActor @Observable
public final class MessagesWatch {
    /// Why there are no alerts.
    public private(set) var problem: AppleDatabaseError?

    @ObservationIgnored private let source: any MessagesSource
    @ObservationIgnored private let names: () -> ContactNames
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let now: () -> Date
    @ObservationIgnored private let post: (Notice) -> Void
    @ObservationIgnored private var loop: Task<Void, Never>?

    @ObservationIgnored private var started: Date?
    @ObservationIgnored private var version: Int?
    /// The newest message at some moments, oldest first. A text can be there before it is complete, so a minute is looked at again.
    @ObservationIgnored private var marks: [(date: Date, row: Int)] = []
    @ObservationIgnored private var announced: [ChatMessage.ID: Int] = [:]

    /// Whether it ever worked, so that an update that loses the permission is noticed but a user who never gave it isn't bothered.
    private static let hasWorked = "messages.alertsHaveWorked"
    /// This many new texts of one conversation at once become one notice.
    private static let many = 4

    public init(source: any MessagesSource, names: @escaping () -> ContactNames, defaults: UserDefaults,
                now: @escaping () -> Date = { .now }, post: @escaping (Notice) -> Void) {
        self.source = source
        self.names = names
        self.defaults = defaults
        self.now = now
        self.post = post
    }

    public func run() {
        guard loop == nil else { return }
        loop = Task { [weak self] in
            while !Task.isCancelled {
                await self?.check()
                try? await Task.sleep(for: .seconds(2), tolerance: .milliseconds(500))
            }
        }
    }

    public func stop() {
        loop?.cancel()
        loop = nil
    }

    func check() async {
        do throws(AppleDatabaseError) {
            let current = try await source.version()
            if started == nil {
                let row = try await source.newest()
                // From here on, also if it was not allowed until now.
                started = now()
                marks = [(now(), row)]
            } else if current != version {
                try await announce()
            }
            version = current
            problem = nil
            defaults.set(true, forKey: Self.hasWorked)
        } catch {
            guard error != .failed, problem != error else { return }
            let isNews = problem == nil && defaults.bool(forKey: Self.hasWorked)
            problem = error
            if isNews {
                defaults.set(false, forKey: Self.hasWorked)
                post(Notice(id: "messages/problem", kind: .messages, title: "Message alerts have stopped", body: error.advice, date: now(),
                            target: .panel(.messages, item: nil)))
            }
        }
    }

    private func announce() async throws(AppleDatabaseError) {
        let newest = try await source.newest()
        let old = marks.last { now().timeIntervalSince($0.date) >= 60 } ?? marks[0]
        marks.removeAll { $0.row < old.row }
        let found = try await source.incoming(after: old.row)
        marks.append((now(), newest))
        announced = announced.filter { $0.value > old.row }
        let new = found.filter { announced[$0.message.id] == nil && $0.message.date >= started! }
        for one in new { announced[one.message.id] = one.message.row }
        let names = names()
        for (_, texts) in Dictionary(grouping: new.filter { !$0.conversation.isMuted }, by: \.conversation.id).sorted(by: { $0.value[0].message.row < $1.value[0].message.row }) {
            if texts.count >= Self.many, let last = texts.last {
                post(notice(last, title: last.conversation.title(names), body: "\(texts.count) new messages", names))
            } else {
                for text in texts { post(notice(text, title: Self.title(text, names), body: text.message.summary, names)) }
            }
        }
    }

    private static func title(_ text: IncomingMessage, _ names: ContactNames) -> String {
        let group = text.conversation.title(names)
        return text.conversation.isGroup ? "\(text.message.sender.map(names.title) ?? "Someone") · \(group)" : group
    }

    private func notice(_ text: IncomingMessage, title: String, body: String, _ names: ContactNames) -> Notice {
        Notice(id: "messages/\(text.message.id)", kind: .messages, title: title, body: body, date: text.message.date,
               target: .panel(.messages, item: text.conversation.id))
    }
}

extension AppleDatabaseError {
    /// What the user can do, for a database that Full Disk Access opens.
    public var advice: String {
        switch self {
        case .notPermitted: "Underlay needs Full Disk Access, in System Settings → Privacy & Security. An update of Underlay can turn it off."
        case .missing: "Messages hasn’t been used on this Mac yet."
        case .unknownFormat: "Underlay can’t read Messages’ data. A macOS update may have changed how it is kept."
        case .failed: "Underlay can’t read Messages’ data right now."
        }
    }
}
