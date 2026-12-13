import Foundation
import SQLite3

public enum AppleDatabaseError: Error, Equatable, Sendable {
    case missing
    /// Full Disk Access is off.
    case notPermitted
    /// A macOS update may have changed it.
    case unknownFormat
    /// It is locked or the disk fails. It may work later.
    case failed
}

/// A database of one of Apple's apps, only to read. Used by one thread at a time.
final class AppleDatabase {
    enum Value: Equatable { case int(Int), text(String) }

    /// The row being read. A column that isn't there, or has another type, is nil.
    struct Row {
        fileprivate let statement: OpaquePointer
        fileprivate let places: [String: Int32]

        private func place(_ column: String, _ types: Int32...) -> Int32? {
            places[column].flatMap { types.contains(sqlite3_column_type(statement, $0)) ? $0 : nil }
        }

        func int(_ column: String) -> Int? { place(column, SQLITE_INTEGER, SQLITE_FLOAT).map { Int(sqlite3_column_int64(statement, $0)) } }
        func double(_ column: String) -> Double? { place(column, SQLITE_INTEGER, SQLITE_FLOAT).map { sqlite3_column_double(statement, $0) } }
        func flag(_ column: String) -> Bool { (int(column) ?? 0) != 0 }
        func text(_ column: String) -> String? { place(column, SQLITE_TEXT).flatMap { sqlite3_column_text(statement, $0) }.map { String(cString: $0) } }

        func data(_ column: String) -> Data? {
            guard let place = place(column, SQLITE_BLOB), let bytes = sqlite3_column_blob(statement, place) else { return nil }
            return Data(bytes: bytes, count: Int(sqlite3_column_bytes(statement, place)))
        }
    }

    private let handle: OpaquePointer

    init(path: String) throws(AppleDatabaseError) {
        // SQLite tells every failure to open alike.
        let file = open(path, O_RDONLY)
        guard file >= 0 else { throw errno == ENOENT || errno == ENOTDIR ? .missing : .notPermitted }
        close(file)
        var handle: OpaquePointer?
        let result = sqlite3_open_v2(path, &handle, SQLITE_OPEN_READONLY | SQLITE_OPEN_NOMUTEX, nil)
        guard result == SQLITE_OK, let handle else {
            sqlite3_close_v2(handle)
            throw .failed
        }
        self.handle = handle
        sqlite3_busy_timeout(handle, 1000)
        _ = try rows("select count(*) as n from sqlite_master") { $0.int("n") }
    }

    deinit { sqlite3_close_v2(handle) }

    func rows<Result>(_ sql: String, _ values: [Value] = [], _ read: (Row) -> Result) throws(AppleDatabaseError) -> [Result] {
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(handle, sql, -1, &statement, nil) == SQLITE_OK, let statement else { throw problem }
        defer { sqlite3_finalize(statement) }
        for (index, value) in values.enumerated() {
            let place = Int32(index + 1)
            switch value {
            case .int(let number): sqlite3_bind_int64(statement, place, Int64(number))
            case .text(let text): sqlite3_bind_text(statement, place, text, -1, unsafeBitCast(-1, to: sqlite3_destructor_type.self))
            }
        }
        var places: [String: Int32] = [:]
        for place in 0..<sqlite3_column_count(statement) { places[String(cString: sqlite3_column_name(statement, place))] = place }
        var results: [Result] = []
        while true {
            switch sqlite3_step(statement) {
            case SQLITE_ROW: results.append(read(Row(statement: statement, places: places)))
            case SQLITE_DONE: return results
            default: throw problem
            }
        }
    }

    private var problem: AppleDatabaseError {
        switch sqlite3_errcode(handle) {
        case SQLITE_NOTADB, SQLITE_CORRUPT, SQLITE_ERROR, SQLITE_READONLY: .unknownFormat
        case SQLITE_AUTH, SQLITE_PERM: .notPermitted
        default: .failed
        }
    }

    /// Empty if there is no such table.
    func columns(of table: String) throws(AppleDatabaseError) -> Set<String> {
        Set(try rows("select name from pragma_table_info(?)", [.text(table)]) { $0.text("name") ?? "" })
    }

    /// Another number after another program changed something.
    var version: Int { (try? rows("pragma data_version") { $0.int("data_version") }.first ?? nil) ?? 0 }
}
