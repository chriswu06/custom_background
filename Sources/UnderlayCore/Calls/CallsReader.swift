import Foundation

/// Reads the history that Phone and FaceTime keep on this Mac. It changes nothing in it and keeps no copy.
final class CallsReader {
    static var standardPath: String {
        URL.homeDirectory.appending(path: "Library/Application Support/CallHistoryDB/CallHistory.storedata").path(percentEncoded: false)
    }

    private let database: AppleDatabase
    private let columns: String
    /// The table that says who took part in each call, with its two columns. The numbers in their names may change.
    private let people: (table: String, call: String, handle: String)?

    init(path: String = CallsReader.standardPath) throws(AppleDatabaseError) {
        database = try AppleDatabase(path: path)
        let there = try database.columns(of: "ZCALLRECORD")
        let needed = ["ZDATE", "ZDURATION", "ZORIGINATED", "ZANSWERED", "ZCALLTYPE", "ZADDRESS"], others = ["ZUNIQUE_ID", "ZNAME", "ZREAD", "ZFILTERED_OUT_REASON"]
        guard there.isSuperset(of: needed) else { throw .unknownFormat }
        columns = (["Z_PK"] + needed + others.map { there.contains($0) ? $0 : "null as \($0)" }).joined(separator: ", ")
        var people: (String, String, String)?
        for table in try database.rows("select name from sqlite_master where type = 'table' and name like 'Z\\_%REMOTEPARTICIPANTHANDLES' escape '\\'", [], { $0.text("name") ?? "" }) {
            let columns = try database.columns(of: table)
            if let call = columns.first(where: { $0.hasSuffix("REMOTEPARTICIPANTCALLS") }), let handle = columns.first(where: { $0.hasSuffix("REMOTEPARTICIPANTHANDLES") }) {
                people = (table, call, handle)
            }
        }
        self.people = people
    }

    var version: Int { database.version }

    func newest() throws(AppleDatabaseError) -> Int { try database.rows("select max(Z_PK) as n from ZCALLRECORD") { $0.int("n") ?? 0 }.first ?? 0 }

    /// Newest first.
    func calls(limit: Int) throws(AppleDatabaseError) -> [Call] { try read("order by ZDATE desc, Z_PK desc limit ?", [.int(limit)]) }

    /// Those added to the history since then, oldest first.
    func calls(after row: Int) throws(AppleDatabaseError) -> [Call] { try read("where Z_PK > ? order by Z_PK", [.int(row)]) }

    private func read(_ condition: String, _ values: [AppleDatabase.Value]) throws(AppleDatabaseError) -> [Call] {
        let rows = try database.rows("select \(columns) from ZCALLRECORD \(condition)", values) { row -> (Int, ([String]) -> Call)? in
            guard let id = row.int("Z_PK"), let date = row.double("ZDATE") else { return nil }
            let address = row.text("ZADDRESS").flatMap { $0.isEmpty ? nil : $0 }, duration = row.double("ZDURATION") ?? 0
            let outcome = Self.outcome(isOutgoing: row.flag("ZORIGINATED"), isAnswered: row.flag("ZANSWERED"), duration: duration)
            let kind: Call.Kind = switch row.int("ZCALLTYPE") {
            case 8: .faceTimeVideo
            case 16: .faceTimeAudio
            default: .phone
            }
            let unique = row.text("ZUNIQUE_ID") ?? "\(id)", name = row.text("ZNAME").flatMap { $0.isEmpty ? nil : $0 }
            let isFiltered = row.flag("ZFILTERED_OUT_REASON"), isSeen = row.flag("ZREAD")
            return (id, { people in
                Call(id: unique, row: id, kind: kind, outcome: outcome, date: Date(timeIntervalSinceReferenceDate: date), duration: duration,
                     people: people.count > 1 ? people : address.map { [$0] } ?? people, callerName: name, isFiltered: isFiltered, isSeen: isSeen)
            })
        }
        .compactMap(\.self)
        let people = try people(of: rows.map(\.0))
        return rows.map { $0.1(people[$0.0] ?? []) }
    }

    /// As Apple's own framework decides it.
    static func outcome(isOutgoing: Bool, isAnswered: Bool, duration: TimeInterval) -> Call.Outcome {
        if duration > 0 { return isOutgoing ? .outgoing : .incoming }
        return isOutgoing ? .cancelled : isAnswered ? .answeredElsewhere : .missed
    }

    private func people(of calls: [Int]) throws(AppleDatabaseError) -> [Int: [String]] {
        guard let people, !calls.isEmpty else { return [:] }
        let rows = try database.rows("""
            select j.\(people.call) as c, h.ZVALUE as v from \(people.table) j join ZHANDLE h on h.Z_PK = j.\(people.handle)
            where j.\(people.call) in (\(calls.map(String.init).joined(separator: ","))) order by h.Z_PK
            """) { ($0.int("c") ?? 0, $0.text("v") ?? "") }
        return Dictionary(grouping: rows.filter { !$0.1.isEmpty }, by: \.0).mapValues { $0.map(\.1) }
    }
}

public protocol CallsSource: Sendable {
    /// Another number after something changed.
    func version() async throws(AppleDatabaseError) -> Int
    /// Newest first.
    func calls(limit: Int) async throws(AppleDatabaseError) -> [Call]
    /// The number of the last one added.
    func newest() async throws(AppleDatabaseError) -> Int
    func calls(after row: Int) async throws(AppleDatabaseError) -> [Call]
}

/// The history on this Mac. After an error it is opened again, since the user may have allowed it meanwhile.
public actor CallsFile: CallsSource {
    private let path: String
    private var reader: CallsReader?
    private var openings = 0

    public init() { path = CallsReader.standardPath }
    init(path: String) { self.path = path }

    private func read<Result>(_ work: (CallsReader) throws(AppleDatabaseError) -> Result) throws(AppleDatabaseError) -> Result {
        do {
            if reader == nil {
                reader = try CallsReader(path: path)
                openings += 1
            }
            return try work(reader!)
        } catch {
            reader = nil
            throw error
        }
    }

    public func version() throws(AppleDatabaseError) -> Int { try read { $0.version } + openings << 32 }
    public func calls(limit: Int) throws(AppleDatabaseError) -> [Call] { try read { reader throws(AppleDatabaseError) in try reader.calls(limit: limit) } }
    public func newest() throws(AppleDatabaseError) -> Int { try read { reader throws(AppleDatabaseError) in try reader.newest() } }
    public func calls(after row: Int) throws(AppleDatabaseError) -> [Call] { try read { reader throws(AppleDatabaseError) in try reader.calls(after: row) } }
}
