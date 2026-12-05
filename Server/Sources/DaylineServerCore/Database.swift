import CSQLite
import Foundation

/// A value bound to or read from SQLite.
enum SQLValue: Sendable, Equatable {
    case null
    case int(Int64)
    case double(Double)
    case text(String)
}

struct SQLiteError: Error, CustomStringConvertible {
    let code: Int32
    let message: String
    var description: String { "SQLite error \(code): \(message)" }
    /// A UNIQUE or PRIMARY KEY constraint failed.
    var isConstraint: Bool { code & 0xFF == SQLITE_CONSTRAINT }
}

/// One result row, by column name.
struct Row {
    let values: [String: SQLValue]

    func text(_ column: String) -> String? {
        if case .text(let text) = values[column] { text } else { nil }
    }

    func int(_ column: String) -> Int64? {
        if case .int(let int) = values[column] { int } else { nil }
    }

    func bool(_ column: String) -> Bool { (int(column) ?? 0) != 0 }

    func date(_ column: String) -> Date? {
        int(column).map { Date(timeIntervalSince1970: Double($0) / 1000) }
    }
}

/// A thin wrapper over the system SQLite. Not thread-safe: `ServerStore` (an actor) owns the only one.
final class Database {
    private var handle: OpaquePointer?

    /// - Parameter path: A file path, or `:memory:` for a throwaway database.
    init(path: String) throws {
        let flags = SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE | SQLITE_OPEN_NOMUTEX
        let result = sqlite3_open_v2(path, &handle, flags, nil)
        guard result == SQLITE_OK else {
            let message = handle.map { String(cString: sqlite3_errmsg($0)) } ?? "cannot open \(path)"
            sqlite3_close_v2(handle)
            throw SQLiteError(code: result, message: message)
        }
        try execute("PRAGMA journal_mode = WAL")
        try execute("PRAGMA foreign_keys = ON")
        try execute("PRAGMA busy_timeout = 5000")
    }

    deinit {
        sqlite3_close_v2(handle)
    }

    /// Runs a statement to completion, ignoring any rows.
    func execute(_ sql: String, _ bindings: [SQLValue] = []) throws {
        _ = try run(sql, bindings, collect: false)
    }

    func query(_ sql: String, _ bindings: [SQLValue] = []) throws -> [Row] {
        try run(sql, bindings, collect: true)
    }

    /// Rows changed by the last INSERT, UPDATE or DELETE.
    var changes: Int { Int(sqlite3_changes(handle)) }

    /// Runs `body` in a transaction, rolling back if it throws.
    func transaction<T>(_ body: () throws -> T) throws -> T {
        try execute("BEGIN IMMEDIATE")
        do {
            let result = try body()
            try execute("COMMIT")
            return result
        } catch {
            try? execute("ROLLBACK")
            throw error
        }
    }

    private func run(_ sql: String, _ bindings: [SQLValue], collect: Bool) throws -> [Row] {
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(handle, sql, -1, &statement, nil) == SQLITE_OK else { throw lastError() }
        defer { sqlite3_finalize(statement) }
        // SQLITE_TRANSIENT: SQLite copies the bytes before the call returns.
        let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
        for (offset, value) in bindings.enumerated() {
            let index = Int32(offset + 1)
            let result: Int32 =
                switch value {
                case .null: sqlite3_bind_null(statement, index)
                case .int(let int): sqlite3_bind_int64(statement, index, int)
                case .double(let double): sqlite3_bind_double(statement, index, double)
                case .text(let text): sqlite3_bind_text(statement, index, text, -1, transient)
                }
            guard result == SQLITE_OK else { throw lastError() }
        }
        var rows: [Row] = []
        while true {
            let step = sqlite3_step(statement)
            if step == SQLITE_DONE { break }
            guard step == SQLITE_ROW else { throw lastError(step) }
            guard collect else { continue }
            var values: [String: SQLValue] = [:]
            for column in 0..<sqlite3_column_count(statement) {
                let name = String(cString: sqlite3_column_name(statement, column))
                switch sqlite3_column_type(statement, column) {
                case SQLITE_INTEGER: values[name] = .int(sqlite3_column_int64(statement, column))
                case SQLITE_FLOAT: values[name] = .double(sqlite3_column_double(statement, column))
                case SQLITE_TEXT: values[name] = .text(String(cString: sqlite3_column_text(statement, column)))
                default: values[name] = .null
                }
            }
            rows.append(Row(values: values))
        }
        return rows
    }

    private func lastError(_ code: Int32? = nil) -> SQLiteError {
        SQLiteError(
            code: code ?? sqlite3_extended_errcode(handle), message: String(cString: sqlite3_errmsg(handle)))
    }
}

extension Date {
    var millis: Int64 { Int64((timeIntervalSince1970 * 1000).rounded()) }
}

extension Date {
    init(millis: Int64) { self.init(timeIntervalSince1970: Double(millis) / 1000) }
}
