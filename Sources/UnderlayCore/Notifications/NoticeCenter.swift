import Foundation
import Observation

/// Takes every notice, and passes it on as the user's switches say: to the feed, which lasts as long as
/// Underlay runs, and to macOS.
@MainActor @Observable
public final class NoticeCenter {
    /// Newest first.
    public private(set) var entries: [Notice] = []
    private var new: Set<Notice.ID> = []

    /// Shows a notice through macOS.
    @ObservationIgnored public var alert: ((Notice) -> Void)?
    @ObservationIgnored private let preferences: (NoticeKind) -> NoticePreferences?

    private static let limit = 100

    /// `preferences` is nil for a kind that is not offered now.
    public init(preferences: @escaping (NoticeKind) -> NoticePreferences?) {
        self.preferences = preferences
    }

    /// How many entries came since the feed was last looked at.
    public var newCount: Int { new.count }
    public func isNew(_ id: Notice.ID) -> Bool { new.contains(id) }

    public func post(_ notice: Notice) {
        guard let preferences = preferences(notice.kind), preferences.isOn else { return }
        if preferences.inFeed {
            entries.removeAll { $0.id == notice.id }
            entries.insert(notice, at: 0)
            new.insert(notice.id)
            while entries.count > Self.limit { new.remove(entries.removeLast().id) }
        }
        if preferences.asAlert { alert?(notice) }
    }

    public func markSeen() { new = [] }

    public func remove(_ id: Notice.ID) {
        entries.removeAll { $0.id == id }
        new.remove(id)
    }

    public func clear() {
        entries = []
        new = []
    }
}
