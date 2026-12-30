import Foundation
import SQLite3

/// A small wrapper around one SQLite file.
final class SQLiteFile {
    struct Failure: Error {}

    /// One result row. Valid only while it is being read.
    struct Row {
        fileprivate let statement: OpaquePointer

        func text(_ column: Int32) -> String? {
            sqlite3_column_text(statement, column).map { String(cString: $0) }
        }

        func integer(_ column: Int32) -> Int? {
            guard sqlite3_column_type(statement, column) != SQLITE_NULL else { return nil }
            return Int(sqlite3_column_int64(statement, column))
        }
    }

    /// Tells SQLite to copy bound text.
    private static let copied = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

    private let handle: OpaquePointer

    init(url: URL, readOnly: Bool = false) throws {
        var opened: OpaquePointer?
        let flags = readOnly ? SQLITE_OPEN_READONLY : SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE
        guard sqlite3_open_v2(url.path, &opened, flags, nil) == SQLITE_OK, let opened else {
            sqlite3_close(opened)
            throw Failure()
        }
        handle = opened
    }

    deinit { sqlite3_close(handle) }

    func run(_ script: String) throws {
        guard sqlite3_exec(handle, script, nil, nil, nil) == SQLITE_OK else { throw Failure() }
    }

    @discardableResult
    func rows<Value>(_ query: String, _ values: [Any?] = [], read: (Row) -> Value) throws -> [Value] {
        let statement = try prepare(query)
        defer { sqlite3_finalize(statement) }
        Self.bind(values, to: statement)
        var found = [Value]()
        while true {
            switch sqlite3_step(statement) {
            case SQLITE_ROW: found.append(read(Row(statement: statement)))
            case SQLITE_DONE: return found
            default: throw Failure()
            }
        }
    }

    /// Runs one statement for each set of values.
    func insert(_ query: String, _ entries: some Sequence<[Any?]>) throws {
        let statement = try prepare(query)
        defer { sqlite3_finalize(statement) }
        for values in entries {
            Self.bind(values, to: statement)
            guard sqlite3_step(statement) == SQLITE_DONE else { throw Failure() }
            sqlite3_reset(statement)
        }
    }

    private func prepare(_ query: String) throws -> OpaquePointer {
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(handle, query, -1, &statement, nil) == SQLITE_OK, let statement else {
            throw Failure()
        }
        return statement
    }

    private static func bind(_ values: [Any?], to statement: OpaquePointer) {
        for (index, value) in values.enumerated() {
            let position = Int32(index + 1)
            switch value {
            case let text as String: sqlite3_bind_text(statement, position, text, -1, copied)
            case let number as Int: sqlite3_bind_int64(statement, position, Int64(number))
            default: sqlite3_bind_null(statement, position)
            }
        }
    }
}
