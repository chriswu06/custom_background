import Foundation

/// Where conversations come from.
public protocol MessagesSource: Sendable {
    /// Another number after something changed.
    func version() async throws(AppleDatabaseError) -> Int
    /// Newest first.
    func conversations() async throws(AppleDatabaseError) -> [Conversation]
    func messages(in conversation: Conversation, limit: Int) async throws(AppleDatabaseError) -> MessagesPage
    /// The number of the newest message there is.
    func newest() async throws(AppleDatabaseError) -> Int
    func incoming(after row: Int) async throws(AppleDatabaseError) -> [IncomingMessage]
}

/// What Messages keeps on this Mac. After an error it opens the database again, since the user may have allowed it meanwhile.
public actor MessagesFile: MessagesSource {
    private let path: String
    private let mutedList: URL
    private let pinnedList: URL
    private var listDates: [Date?] = []
    private var reader: MessagesReader?
    private var openings = 0

    public init() {
        self.init(path: MessagesReader.standardPath,
                  mutedList: .homeDirectory.appending(path: "Library/Preferences/com.apple.MobileSMS.CKDNDList.plist"),
                  pinnedList: .homeDirectory.appending(path: "Library/Preferences/com.apple.messages.pinning.plist"))
    }

    init(path: String, mutedList: URL, pinnedList: URL = URL(filePath: "/dev/null")) {
        self.path = path
        self.mutedList = mutedList
        self.pinnedList = pinnedList
    }

    private func read<Result>(_ work: (MessagesReader) throws(AppleDatabaseError) -> Result) throws(AppleDatabaseError) -> Result {
        do {
            if reader == nil {
                reader = try MessagesReader(path: path)
                openings += 1
            }
            return try work(reader!)
        } catch {
            reader = nil
            throw error
        }
    }

    public func version() throws(AppleDatabaseError) -> Int {
        // Muting and pinning change nothing in the database.
        let dates = [mutedList, pinnedList].map { (try? FileManager.default.attributesOfItem(atPath: $0.path(percentEncoded: false)))?[.modificationDate] as? Date }
        if dates != listDates {
            listDates = dates
            openings += 1
        }
        return try read { $0.version } + openings << 32
    }

    public func conversations() throws(AppleDatabaseError) -> [Conversation] {
        let muted = muted(), pins = pins()
        return try read { reader throws(AppleDatabaseError) in try reader.conversations() }.map { conversation in
            var conversation = Self.marked(conversation, muted)
            conversation.pin = pins.firstIndex(where: conversation.pinIDs.contains)
            return conversation
        }
    }

    public func messages(in conversation: Conversation, limit: Int) throws(AppleDatabaseError) -> MessagesPage {
        try read { reader throws(AppleDatabaseError) in try reader.messages(in: conversation, limit: limit) }
    }

    public func newest() throws(AppleDatabaseError) -> Int { try read { reader throws(AppleDatabaseError) in try reader.newest() } }

    public func incoming(after row: Int) throws(AppleDatabaseError) -> [IncomingMessage] {
        let found = try read { reader throws(AppleDatabaseError) in try reader.incoming(after: row) }
        guard !found.isEmpty else { return [] }
        let muted = muted()
        return found.map { IncomingMessage(conversation: Self.marked($0.conversation, muted), message: $0.message) }
    }

    private static func marked(_ conversation: Conversation, _ muted: Set<String>) -> Conversation {
        var conversation = conversation
        conversation.isMuted = !conversation.groupIDs.isDisjoint(with: muted)
        return conversation
    }

    /// In the order they have in Messages. If it can't be read, nothing is pinned.
    private func pins() -> [String] {
        guard let data = try? Data(contentsOf: pinnedList),
              let list = (try? PropertyListSerialization.propertyList(from: data, format: nil)) as? [String: Any] else { return [] }
        return (list["pD"] as? [String: Any])?["pP"] as? [String] ?? []
    }

    /// Messages notes until when each is muted, as seconds since 1970. If it can't be read, nothing counts as muted.
    private func muted() -> Set<String> {
        guard let data = try? Data(contentsOf: mutedList),
              let list = (try? PropertyListSerialization.propertyList(from: data, format: nil)) as? [String: Any],
              let until = list["CKDNDListKey"] as? [String: Any] else { return [] }
        let now = Date.now.timeIntervalSince1970
        return Set(until.filter { ($0.value as? NSNumber)?.doubleValue ?? 0 > now }.keys)
    }
}
