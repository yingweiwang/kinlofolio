import Foundation
import KinlofolioLibrary
#if canImport(SQLite3)
import SQLite3
#else
import CSQLite
#endif

enum SQLiteValue: Sendable {
    case text(String)
    case integer(Int64)
    case double(Double)
    case blob(Data)
    case null
}

final class SQLiteConnection {
    private var handle: OpaquePointer?
    private var statements: [String: OpaquePointer] = [:]
    private var depth = 0

    init(path: String, readOnly: Bool = false) throws {
        let flags = (readOnly ? SQLITE_OPEN_READONLY : SQLITE_OPEN_CREATE | SQLITE_OPEN_READWRITE) | SQLITE_OPEN_FULLMUTEX
        let rc = sqlite3_open_v2(path, &handle, flags, nil)
        if rc != SQLITE_OK {
            sqlite3_close(handle)
            throw LibraryError("unable to open catalog (\(rc))")
        }
    }

    deinit {
        for statement in statements.values {
            sqlite3_finalize(statement)
        }
        if handle != nil {
            sqlite3_close(handle)
        }
    }

    func execute(_ sql: String) throws {
        try check(sqlite3_exec(handle, sql, nil, nil, nil), sql)
    }

    func transaction(_ body: () throws -> Void) throws {
        if depth > 0 {
            try body()
            return
        }
        try execute("BEGIN IMMEDIATE")
        depth = 1
        do {
            try body()
            depth = 0
            try execute("COMMIT")
        } catch {
            depth = 0
            sqlite3_exec(handle, "ROLLBACK", nil, nil, nil)
            throw error
        }
    }

    func run(_ sql: String, _ bindings: [SQLiteValue] = []) throws {
        let statement = try statement(sql)
        defer { sqlite3_reset(statement) }
        try bind(statement, bindings)
        let rc = sqlite3_step(statement)
        if rc != SQLITE_DONE && rc != SQLITE_ROW {
            throw error("step", rc)
        }
    }

    func query(_ sql: String, _ bindings: [SQLiteValue] = [], _ row: (SQLiteRow) throws -> Void) throws {
        let statement = try statement(sql)
        defer { sqlite3_reset(statement) }
        try bind(statement, bindings)
        while true {
            let rc = sqlite3_step(statement)
            if rc == SQLITE_ROW {
                try row(SQLiteRow(statement: statement))
            } else if rc == SQLITE_DONE {
                return
            } else {
                throw error("query", rc)
            }
        }
    }

    func int(_ sql: String, _ bindings: [SQLiteValue] = []) throws -> Int64 {
        var value: Int64 = 0
        var found = false
        try query(sql, bindings) { row in
            if !found {
                value = row.int(0)
                found = true
            }
        }
        return value
    }

    var lastRowID: Int64 { sqlite3_last_insert_rowid(handle) }

    private func statement(_ sql: String) throws -> OpaquePointer {
        if let existing = statements[sql] { return existing }
        var statement: OpaquePointer?
        let rc = sqlite3_prepare_v2(handle, sql, -1, &statement, nil)
        guard rc == SQLITE_OK, let statement else { throw error("prepare", rc) }
        statements[sql] = statement
        return statement
    }

    private func bind(_ statement: OpaquePointer, _ bindings: [SQLiteValue]) throws {
        sqlite3_clear_bindings(statement)
        for (offset, value) in bindings.enumerated() {
            let index = Int32(offset + 1)
            let rc: Int32
            switch value {
            case .null:
                rc = sqlite3_bind_null(statement, index)
            case .integer(let int):
                rc = sqlite3_bind_int64(statement, index, int)
            case .double(let double):
                rc = sqlite3_bind_double(statement, index, double)
            case .text(let text):
                rc = bindText(statement, index, text)
            case .blob(let data):
                rc = data.withUnsafeBytes { raw in
                    sqlite3_bind_blob(statement, index, raw.baseAddress, Int32(raw.count), transient)
                }
            }
            if rc != SQLITE_OK { throw error("bind", rc) }
        }
    }

    private func bindText(_ statement: OpaquePointer, _ index: Int32, _ text: String) -> Int32 {
        text.withCString { cString in
            sqlite3_bind_text(statement, index, cString, -1, transient)
        }
    }

    private func check(_ rc: Int32, _ sql: String) throws {
        if rc != SQLITE_OK { throw error(sql, rc) }
    }

    private func error(_ action: String, _ rc: Int32) -> LibraryError {
        let message = handle.flatMap { sqlite3_errmsg($0) }.map { String(cString: $0) } ?? "unknown"
        return LibraryError("sqlite \(action) failed (\(rc)): \(message)")
    }
}

private let transient: sqlite3_destructor_type = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

struct SQLiteRow {
    let statement: OpaquePointer

    func int(_ index: Int32) -> Int64 { sqlite3_column_int64(statement, index) }

    func double(_ index: Int32) -> Double { sqlite3_column_double(statement, index) }

    func text(_ index: Int32) -> String? {
        if sqlite3_column_type(statement, index) == SQLITE_NULL { return nil }
        guard let raw = sqlite3_column_text(statement, index) else { return nil }
        return String(cString: raw)
    }

    func blob(_ index: Int32) -> Data? {
        if sqlite3_column_type(statement, index) == SQLITE_NULL { return nil }
        guard let raw = sqlite3_column_blob(statement, index) else { return Data() }
        let count = Int(sqlite3_column_bytes(statement, index))
        return Data(bytes: raw, count: count)
    }

    func isNull(_ index: Int32) -> Bool { sqlite3_column_type(statement, index) == SQLITE_NULL }
}

enum LibraryJSON {
    static func encode<T: Encodable>(_ value: T) throws -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return String(decoding: try encoder.encode(value), as: UTF8.self)
    }

    static func decode<T: Decodable>(_ type: T.Type, _ text: String) throws -> T {
        try JSONDecoder().decode(type, from: Data(text.utf8))
    }
}
