import Foundation
import SQLite3
import Testing
@testable import UnderlayCore

/// A database in the temporary folder that a test writes itself.
final class TestDatabase {
    let path = FileManager.default.temporaryDirectory.appending(path: "underlay-db-\(UUID().uuidString).sqlite").path
    private var handle: OpaquePointer?

    init(_ statements: String = "") {
        sqlite3_open(path, &handle)
        run("pragma journal_mode=wal;" + statements)
    }

    deinit {
        sqlite3_close_v2(handle)
        for end in ["", "-wal", "-shm"] { try? FileManager.default.removeItem(atPath: path + end) }
    }

    func run(_ sql: String, _ values: [Any?] = []) {
        if values.isEmpty {
            let result = sqlite3_exec(handle, sql, nil, nil, nil)
            precondition(result == SQLITE_OK, String(cString: sqlite3_errmsg(handle)))
            return
        }
        var statement: OpaquePointer?
        precondition(sqlite3_prepare_v2(handle, sql, -1, &statement, nil) == SQLITE_OK, String(cString: sqlite3_errmsg(handle)))
        defer { sqlite3_finalize(statement) }
        let copy = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
        for (index, value) in values.enumerated() {
            let place = Int32(index + 1)
            switch value {
            case let number as Int: sqlite3_bind_int64(statement, place, Int64(number))
            case let number as Double: sqlite3_bind_double(statement, place, number)
            case let text as String: sqlite3_bind_text(statement, place, text, -1, copy)
            case let data as Data: data.withUnsafeBytes { _ = sqlite3_bind_blob(statement, place, $0.baseAddress, Int32(data.count), copy) }
            default: sqlite3_bind_null(statement, place)
            }
        }
        precondition(sqlite3_step(statement) == SQLITE_DONE, String(cString: sqlite3_errmsg(handle)))
    }
}

@Suite struct AppleDatabaseTests {
    @Test func readsEveryKindOfValue() throws {
        let file = TestDatabase("create table t (a, b, c, d, e);")
        file.run("insert into t values (?,?,?,?,?)", [7, 1.5, "ä", Data([1, 2]), nil])
        let database = try AppleDatabase(path: file.path)
        let rows = try database.rows("select * from t where a = ? and c = ?", [.int(7), .text("ä")]) { ($0.int("a"), $0.double("b"), $0.text("c"), $0.data("d"), $0.text("e"), $0.int("e")) }
        #expect(rows.count == 1)
        #expect(rows[0] == (7, 1.5, "ä", Data([1, 2]), nil, nil))
        #expect(try database.columns(of: "t") == ["a", "b", "c", "d", "e"])
        #expect(try database.columns(of: "nothing").isEmpty)
    }

    @Test func neverWrites() throws {
        let file = TestDatabase("create table t (a);")
        let database = try AppleDatabase(path: file.path)
        #expect(throws: AppleDatabaseError.self) { try database.rows("insert into t values (1)") { _ in } }
    }

    @Test func tellsWhatIsWrong() throws {
        #expect(throws: AppleDatabaseError.missing) { try AppleDatabase(path: "/tmp/underlay-none/x.db") }
        let file = TestDatabase("create table t (a);")
        chmod(file.path, 0)
        #expect(throws: AppleDatabaseError.notPermitted) { try AppleDatabase(path: file.path) }
        chmod(file.path, 0o600)
        let text = FileManager.default.temporaryDirectory.appending(path: "underlay-\(UUID().uuidString)")
        try Data(String(repeating: "no database", count: 99).utf8).write(to: text)
        defer { try? FileManager.default.removeItem(at: text) }
        #expect(throws: AppleDatabaseError.unknownFormat) { try AppleDatabase(path: text.path) }
        #expect(throws: AppleDatabaseError.unknownFormat) { try AppleDatabase(path: file.path).rows("select nothing from t") { _ in } }
    }

    @Test func noticesChangesOfOthers() throws {
        let file = TestDatabase("create table t (a);")
        let database = try AppleDatabase(path: file.path)
        let before = database.version
        #expect(database.version == before)
        file.run("insert into t values (1)")
        #expect(database.version != before)
    }
}

@Suite struct ContactNamesTests {
    private let names = ContactNames([
        .init(name: "Sam Reed", addresses: ["(555) 010-0123", "Sam@Example.com"]),
        .init(name: "Lena Vogt", addresses: ["0151 2345678"]),
        .init(name: "Info", addresses: ["4636"]),
        .init(name: "Amélie Roux", addresses: ["06 12 34 56 78"]),
        .init(name: "Ola Berg", addresses: ["+47 412 34 567"]),
        .init(name: "", addresses: ["+15550100999"]),
    ])

    @Test(arguments: [("+15550100123", "Sam Reed"), ("5550100123", "Sam Reed"), ("sam@example.com", "Sam Reed"), ("+491512345678", "Lena Vogt"),
                      ("+33612345678", "Amélie Roux"), ("41234567", "Ola Berg"), ("+4741234567", "Ola Berg"), ("0047 41234567", "Ola Berg"),
                      ("4636", "Info"), ("14636", nil), ("+15550100999", nil), ("", nil), ("other@example.com", nil)])
    func finds(address: String, name: String?) { #expect(names.name(for: address) == name) }

    @Test func numbersAreShownReadably() {
        #expect(ContactNames.readable("+15550100123") == "+1 (555) 010-0123")
        #expect(ContactNames.readable("+491512345678") == "+491512345678")
        #expect(ContactNames.readable("sam@example.com") == "sam@example.com")
    }

    @Test func twoPeopleWithOneNumber() {
        let names = ContactNames([.init(name: "A", addresses: ["5550100123"]), .init(name: "B", addresses: ["5550100123"])])
        #expect(names.name(for: "5550100123") == "A")
    }
}
