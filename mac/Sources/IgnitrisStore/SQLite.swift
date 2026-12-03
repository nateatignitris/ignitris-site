import Foundation
import SQLite3

public struct StoreError: Error, CustomStringConvertible, Sendable {
    public let code: Int32
    public let message: String
    public var description: String { "Storage error \(code): \(message)" }

    init(_ code: Int32, _ message: String) { self.code = code; self.message = message }
    init(db: OpaquePointer?, code: Int32) {
        self.code = code
        message = db.flatMap { sqlite3_errmsg($0) }.map { String(cString: $0) } ?? "unknown"
    }
}

private let SQLITE_TRANSIENT = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

/// A small, strict wrapper over SQLite: every call checks its result, statements are always finalized.
final class SQLite {
    let handle: OpaquePointer

    init(path: String) throws {
        var db: OpaquePointer?
        let flags = SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE | SQLITE_OPEN_FULLMUTEX
        let rc = sqlite3_open_v2(path, &db, flags, nil)
        guard rc == SQLITE_OK, let db else {
            let err = StoreError(db: db, code: rc)
            sqlite3_close(db)
            throw err
        }
        handle = db
        sqlite3_extended_result_codes(db, 1)
    }

    deinit { sqlite3_close_v2(handle) }

    func exec(_ sql: String) throws {
        var err: UnsafeMutablePointer<CChar>?
        let rc = sqlite3_exec(handle, sql, nil, nil, &err)
        if rc != SQLITE_OK {
            let msg = err.map { String(cString: $0) } ?? "unknown"
            sqlite3_free(err)
            throw StoreError(rc, msg)
        }
    }

    func prepare(_ sql: String) throws -> Statement { try Statement(db: self, sql: sql) }

    /// Runs `body` in one IMMEDIATE transaction: all of it lands, or none of it.
    func transaction<T>(_ body: () throws -> T) throws -> T {
        try exec("BEGIN IMMEDIATE")
        do {
            let v = try body()
            try exec("COMMIT")
            return v
        } catch {
            try? exec("ROLLBACK")
            throw error
        }
    }

    func scalarString(_ sql: String) throws -> String? {
        let s = try prepare(sql)
        return try s.step() ? s.string(0) : nil
    }

    func scalarInt(_ sql: String) throws -> Int {
        let s = try prepare(sql)
        return try s.step() ? s.int(0) : 0
    }
}

final class Statement {
    private let db: SQLite
    private var stmt: OpaquePointer?

    init(db: SQLite, sql: String) throws {
        self.db = db
        let rc = sqlite3_prepare_v2(db.handle, sql, -1, &stmt, nil)
        guard rc == SQLITE_OK else { throw StoreError(db: db.handle, code: rc) }
    }

    deinit { sqlite3_finalize(stmt) }

    @discardableResult
    func bind(_ values: Any?...) throws -> Statement {
        for (i, v) in values.enumerated() {
            let idx = Int32(i + 1)
            let rc: Int32
            switch v {
            case nil: rc = sqlite3_bind_null(stmt, idx)
            case let x as Int: rc = sqlite3_bind_int64(stmt, idx, Int64(x))
            case let x as Int64: rc = sqlite3_bind_int64(stmt, idx, x)
            case let x as Bool: rc = sqlite3_bind_int64(stmt, idx, x ? 1 : 0)
            case let x as Double: rc = sqlite3_bind_double(stmt, idx, x)
            case let x as String: rc = sqlite3_bind_text(stmt, idx, x, -1, SQLITE_TRANSIENT)
            case let x as Data:
                rc = x.withUnsafeBytes { sqlite3_bind_blob(stmt, idx, $0.baseAddress, Int32(x.count), SQLITE_TRANSIENT) }
            default: throw StoreError(SQLITE_MISMATCH, "Can't store a value of type \(type(of: v))")
            }
            guard rc == SQLITE_OK else { throw StoreError(db: db.handle, code: rc) }
        }
        return self
    }

    /// Steps once. True while there is a row to read.
    func step() throws -> Bool {
        let rc = sqlite3_step(stmt)
        switch rc {
        case SQLITE_ROW: return true
        case SQLITE_DONE: return false
        default: throw StoreError(db: db.handle, code: rc)
        }
    }

    func run() throws { while try step() {} }

    func reset() { sqlite3_reset(stmt); sqlite3_clear_bindings(stmt) }

    func int(_ i: Int32) -> Int { Int(sqlite3_column_int64(stmt, i)) }
    func double(_ i: Int32) -> Double { sqlite3_column_double(stmt, i) }
    func string(_ i: Int32) -> String? { sqlite3_column_text(stmt, i).map { String(cString: $0) } }
    func data(_ i: Int32) -> Data {
        let n = Int(sqlite3_column_bytes(stmt, i))
        guard n > 0, let p = sqlite3_column_blob(stmt, i) else { return Data() }
        return Data(bytes: p, count: n)
    }
}
