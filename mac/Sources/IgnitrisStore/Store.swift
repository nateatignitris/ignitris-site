import Foundation
import CryptoKit
import SQLite3
import os
import IgnitrisCore

private let storeLog = Logger(subsystem: "com.ignitris.mac", category: "store")

// Everything Ignitris keeps on this Mac lives in one SQLite file:
//   • workspaces: each with the snapshot it was built from, fixed forever, and that snapshot's SHA-256;
//   • the ledger: every approval, changed offer, stage change and setting, append-only and hash-chained;
//   • reads: every batch of data read from the business (a member file today, daily reads later), kept
//     whole with its SHA-256, which the ledger entry for that read also records.
// The database refuses to edit or delete a ledger row, a read or a snapshot (triggers), every write is one
// transaction, and the file is checked on open and backed up once a day.

public struct WorkspaceRecord: Sendable, Hashable, Identifiable {
    public let id: String
    public let name: String
    public let vertical: String
    /// "sample" for fictional demo data, "live" for a real business.
    public let kind: String
    /// Real time the workspace was created.
    public let createdAt: Date
    /// Day shift applied to the snapshot's dates (sample workspaces only).
    public let dayShift: Int
    public let snapshotSHA256: String

    public var isSample: Bool { kind == "sample" }
}

/// One batch of data read from the business, as stored.
public struct ReadRecord: Sendable, Hashable, Identifiable {
    public let id: Int
    public let workspaceID: String
    /// Real time the data was read.
    public let at: Date
    /// What was read, such as "members".
    public let source: String
    public let sha256: String
    public let bytes: Int
}

public struct LedgerCheck: Sendable, Hashable {
    public let entries: Int
    /// The first entry whose hash doesn't match, if any.
    public let brokenAt: Int?
    public let head: String
    public var isIntact: Bool { brokenAt == nil }
}

@MainActor
public final class Store {
    public let url: URL
    private let db: SQLite
    private static let schemaVersion = 3

    public static var defaultDirectory: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support")
        return base.appendingPathComponent("Ignitris", isDirectory: true)
    }

    public init(url: URL) throws {
        self.url = url
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        db = try SQLite(path: url.path)
        try db.exec("PRAGMA journal_mode = WAL")
        try db.exec("PRAGMA synchronous = FULL")
        try db.exec("PRAGMA foreign_keys = ON")
        try db.exec("PRAGMA busy_timeout = 5000")
        let check = try db.scalarString("PRAGMA quick_check") ?? "no answer"
        guard check == "ok" else { throw StoreError(SQLITE_CORRUPT, "The database failed its check: \(check)") }
        try migrate()
    }

    private func migrate() throws {
        let v = try db.scalarInt("PRAGMA user_version")
        if v > Self.schemaVersion {
            throw StoreError(SQLITE_ERROR, "This data was saved by a newer version of Ignitris. Update the app to open it.")
        }
        if v < 1 { try createVersion1() }
        if v < 2 { try createVersion2() }
        // Version 3 changes no table. It marks that the ledger may hold come-back lists, which an older Ignitris
        // can't read: that version then says to update instead of failing on an entry it doesn't know.
        if v < 3 { try db.exec("PRAGMA user_version = 3") }
    }

    private func createVersion1() throws {
        try db.transaction {
            try db.exec("""
            CREATE TABLE workspaces (
                id TEXT PRIMARY KEY,
                name TEXT NOT NULL,
                vertical TEXT NOT NULL,
                kind TEXT NOT NULL CHECK (kind IN ('sample', 'live')),
                created_at REAL NOT NULL,
                day_shift INTEGER NOT NULL,
                snapshot BLOB NOT NULL,
                snapshot_sha256 TEXT NOT NULL,
                active INTEGER NOT NULL DEFAULT 0
            );
            CREATE TABLE ledger (
                seq INTEGER PRIMARY KEY AUTOINCREMENT,
                workspace_id TEXT NOT NULL REFERENCES workspaces(id),
                t_ms INTEGER NOT NULL,
                actor TEXT NOT NULL,
                kind TEXT NOT NULL,
                payload TEXT NOT NULL,
                prev_hash TEXT NOT NULL,
                hash TEXT NOT NULL UNIQUE
            );
            CREATE INDEX ledger_by_workspace ON ledger(workspace_id, seq);
            CREATE TRIGGER ledger_no_update BEFORE UPDATE ON ledger
                BEGIN SELECT RAISE(ABORT, 'The ledger is append-only'); END;
            CREATE TRIGGER ledger_no_delete BEFORE DELETE ON ledger
                BEGIN SELECT RAISE(ABORT, 'The ledger is append-only'); END;
            CREATE TRIGGER snapshot_fixed BEFORE UPDATE OF snapshot, snapshot_sha256, day_shift, kind ON workspaces
                BEGIN SELECT RAISE(ABORT, 'A workspace snapshot never changes'); END;
            PRAGMA user_version = 1;
            """)
        }
    }

    /// Version 2 adds reads: data read from the business, kept whole and fingerprinted.
    private func createVersion2() throws {
        try db.transaction {
            try db.exec("""
            CREATE TABLE reads (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                workspace_id TEXT NOT NULL REFERENCES workspaces(id),
                t_ms INTEGER NOT NULL,
                source TEXT NOT NULL,
                data BLOB NOT NULL,
                sha256 TEXT NOT NULL
            );
            CREATE INDEX reads_by_workspace ON reads(workspace_id, source, id);
            CREATE TRIGGER reads_no_update BEFORE UPDATE ON reads
                BEGIN SELECT RAISE(ABORT, 'A read never changes'); END;
            CREATE TRIGGER reads_no_delete BEFORE DELETE ON reads
                BEGIN SELECT RAISE(ABORT, 'A read is never deleted'); END;
            PRAGMA user_version = 2;
            """)
        }
    }

    // MARK: Workspaces

    private func record(_ s: Statement) -> WorkspaceRecord {
        WorkspaceRecord(id: s.string(0) ?? "", name: s.string(1) ?? "", vertical: s.string(2) ?? "fitness", kind: s.string(6) ?? "live",
                        createdAt: Date(timeIntervalSince1970: s.double(3)), dayShift: s.int(4), snapshotSHA256: s.string(5) ?? "")
    }

    public func activeWorkspace() throws -> WorkspaceRecord? {
        let s = try db.prepare("SELECT id, name, vertical, created_at, day_shift, snapshot_sha256, kind FROM workspaces WHERE active = 1 LIMIT 1")
        return try s.step() ? record(s) : nil
    }

    public func workspaces() throws -> [WorkspaceRecord] {
        let s = try db.prepare("SELECT id, name, vertical, created_at, day_shift, snapshot_sha256, kind FROM workspaces ORDER BY created_at")
        var out: [WorkspaceRecord] = []
        while try s.step() { out.append(record(s)) }
        return out
    }

    /// Adds a workspace from a snapshot and makes it the active one. The snapshot is checked first.
    /// A gym's own workspace starts with its first read (the member file, if any) and the ledger entries that
    /// record its setup, all in the same transaction: the workspace exists with all of them or not at all.
    @discardableResult
    public func createWorkspace(name: String, vertical: String, kind: String = "live", snapshot: Data, dayShift: Int, now: Date = Date(),
                                read: (source: String, data: Data)? = nil, events: [Event] = [], actor: String = "") throws -> WorkspaceRecord {
        _ = try Snapshot.decode(snapshot)
        let id = UUID().uuidString.lowercased()
        let sha = Self.sha256(snapshot)
        let rec = WorkspaceRecord(id: id, name: name, vertical: vertical, kind: kind, createdAt: now, dayShift: dayShift, snapshotSHA256: sha)
        try db.transaction {
            try db.prepare("UPDATE workspaces SET active = 0 WHERE active = 1").run()
            try db.prepare("INSERT INTO workspaces (id, name, vertical, kind, created_at, day_shift, snapshot, snapshot_sha256, active) VALUES (?, ?, ?, ?, ?, ?, ?, ?, 1)")
                .bind(id, name, vertical, kind, now.timeIntervalSince1970, dayShift, snapshot, sha).run()
            if let read { _ = try insertRead(read.data, source: read.source, at: now, workspace: rec) }
            _ = try appendRows(events, actor: actor, at: now, workspace: rec)
        }
        return rec
    }

    /// Makes an existing workspace the one Ignitris opens.
    public func activate(_ ws: WorkspaceRecord) throws {
        try db.transaction {
            try db.prepare("UPDATE workspaces SET active = 0 WHERE active = 1").run()
            try db.prepare("UPDATE workspaces SET active = 1 WHERE id = ?").bind(ws.id).run()
        }
    }

    // MARK: Reads

    private func insertRead(_ data: Data, source: String, at: Date, workspace ws: WorkspaceRecord) throws -> ReadRecord {
        let sha = Self.sha256(data)
        let tms = Int64((at.timeIntervalSince1970 * 1000).rounded())
        try db.prepare("INSERT INTO reads (workspace_id, t_ms, source, data, sha256) VALUES (?, ?, ?, ?, ?)")
            .bind(ws.id, tms, source, data, sha).run()
        let id = try db.scalarInt("SELECT last_insert_rowid()")
        return ReadRecord(id: id, workspaceID: ws.id, at: Date(timeIntervalSince1970: Double(tms) / 1000), source: source, sha256: sha, bytes: data.count)
    }

    /// Stores a read and its ledger entries in one transaction.
    @discardableResult
    public func addRead(_ data: Data, source: String, events: [Event], actor: String, at: Date, workspace ws: WorkspaceRecord) throws -> (ReadRecord, [Recorded]) {
        let (r, recs) = try addReads([(source, data)], events: events, actor: actor, at: at, workspace: ws)
        return (r[0], recs)
    }

    /// Stores several reads and their ledger entries in one transaction: all of them, or none.
    @discardableResult
    public func addReads(_ reads: [(source: String, data: Data)], events: [Event], actor: String, at: Date,
                         workspace ws: WorkspaceRecord) throws -> ([ReadRecord], [Recorded]) {
        try db.transaction {
            let r = try reads.map { try insertRead($0.data, source: $0.source, at: at, workspace: ws) }
            return (r, try appendRows(events, actor: actor, at: at, workspace: ws))
        }
    }

    /// Every read from a source, oldest first, each checked against its fingerprint.
    public func allReads(for ws: WorkspaceRecord, source: String) throws -> [(ReadRecord, Data)] {
        let s = try db.prepare("SELECT id, t_ms, data, sha256 FROM reads WHERE workspace_id = ? AND source = ? ORDER BY id").bind(ws.id, source)
        var out: [(ReadRecord, Data)] = []
        while try s.step() {
            let data = s.data(2), sha = s.string(3) ?? ""
            guard Self.sha256(data) == sha else {
                throw StoreError(SQLITE_CORRUPT, "The \(source) data no longer matches its fingerprint.")
            }
            out.append((ReadRecord(id: s.int(0), workspaceID: ws.id, at: Date(timeIntervalSince1970: s.double(1) / 1000), source: source, sha256: sha, bytes: data.count), data))
        }
        return out
    }

    /// The newest read from a source, after checking it still matches its fingerprint.
    public func latestRead(for ws: WorkspaceRecord, source: String) throws -> (ReadRecord, Data)? {
        let s = try db.prepare("SELECT id, t_ms, data, sha256 FROM reads WHERE workspace_id = ? AND source = ? ORDER BY id DESC LIMIT 1")
            .bind(ws.id, source)
        guard try s.step() else { return nil }
        let data = s.data(2), sha = s.string(3) ?? ""
        guard Self.sha256(data) == sha else {
            throw StoreError(SQLITE_CORRUPT, "The \(source) data no longer matches its fingerprint.")
        }
        return (ReadRecord(id: s.int(0), workspaceID: ws.id, at: Date(timeIntervalSince1970: s.double(1) / 1000), source: source, sha256: sha, bytes: data.count), data)
    }

    public func reads(for ws: WorkspaceRecord) throws -> [ReadRecord] {
        let s = try db.prepare("SELECT id, t_ms, source, sha256, length(data) FROM reads WHERE workspace_id = ? ORDER BY id").bind(ws.id)
        var out: [ReadRecord] = []
        while try s.step() {
            out.append(ReadRecord(id: s.int(0), workspaceID: ws.id, at: Date(timeIntervalSince1970: s.double(1) / 1000),
                                  source: s.string(2) ?? "", sha256: s.string(3) ?? "", bytes: s.int(4)))
        }
        return out
    }

    /// The workspace's snapshot, after checking it still matches the hash taken when it was added.
    public func snapshot(for ws: WorkspaceRecord) throws -> Snapshot {
        let s = try db.prepare("SELECT snapshot FROM workspaces WHERE id = ?").bind(ws.id)
        guard try s.step() else { throw StoreError(SQLITE_NOTFOUND, "Workspace not found") }
        let data = s.data(0)
        guard Self.sha256(data) == ws.snapshotSHA256 else {
            throw StoreError(SQLITE_CORRUPT, "This workspace’s data no longer matches its fingerprint.")
        }
        return try Snapshot.decode(data)
    }

    // MARK: Ledger

    /// The first link of a workspace's chain: ties the ledger to the exact data it is about.
    public static func genesis(_ ws: WorkspaceRecord) -> String { sha256(Data("ignitris-ledger-v1|\(ws.id)|\(ws.snapshotSHA256)".utf8)) }

    static func entryHash(prev: String, seq: Int, workspace: String, tms: Int64, actor: String, kind: String, payload: String) -> String {
        sha256(Data([prev, String(seq), workspace, String(tms), actor, kind, payload].joined(separator: "|").utf8))
    }

    static func encode(_ e: Event) throws -> String {
        let enc = JSONEncoder()
        enc.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return String(decoding: try enc.encode(e), as: UTF8.self)
    }

    /// Records events in one transaction, each chained to the one before.
    @discardableResult
    public func append(_ events: [Event], actor: String, at: Date, workspace ws: WorkspaceRecord) throws -> [Recorded] {
        guard !events.isEmpty else { return [] }
        return try db.transaction { try appendRows(events, actor: actor, at: at, workspace: ws) }
    }

    /// Chains events onto the ledger. Must run inside a transaction.
    private func appendRows(_ events: [Event], actor: String, at: Date, workspace ws: WorkspaceRecord) throws -> [Recorded] {
        guard !events.isEmpty else { return [] }
        let head = try db.prepare("SELECT hash FROM ledger WHERE workspace_id = ? ORDER BY seq DESC LIMIT 1").bind(ws.id)
        var prev = try head.step() ? (head.string(0) ?? Self.genesis(ws)) : Self.genesis(ws)
        var seq = try db.scalarInt("SELECT COALESCE(MAX(seq), 0) FROM ledger")
        let tms = Int64((at.timeIntervalSince1970 * 1000).rounded())
        let insert = try db.prepare("INSERT INTO ledger (seq, workspace_id, t_ms, actor, kind, payload, prev_hash, hash) VALUES (?, ?, ?, ?, ?, ?, ?, ?)")
        var out: [Recorded] = []
        for e in events {
            seq += 1
            let payload = try Self.encode(e)
            let hash = Self.entryHash(prev: prev, seq: seq, workspace: ws.id, tms: tms, actor: actor, kind: e.kind, payload: payload)
            try insert.bind(seq, ws.id, tms, actor, e.kind, payload, prev, hash).run()
            insert.reset()
            out.append(Recorded(seq: seq, at: Date(timeIntervalSince1970: Double(tms) / 1000), actor: actor, event: e))
            prev = hash
        }
        return out
    }

    public func records(for ws: WorkspaceRecord) throws -> [Recorded] {
        let s = try db.prepare("SELECT seq, t_ms, actor, payload FROM ledger WHERE workspace_id = ? ORDER BY seq").bind(ws.id)
        let dec = JSONDecoder()
        var out: [Recorded] = []
        while try s.step() {
            let e = try dec.decode(Event.self, from: Data((s.string(3) ?? "").utf8))
            out.append(Recorded(seq: s.int(0), at: Date(timeIntervalSince1970: s.double(1) / 1000), actor: s.string(2) ?? "", event: e))
        }
        return out
    }

    /// Walks the chain and recomputes every hash.
    public func verify(_ ws: WorkspaceRecord) throws -> LedgerCheck {
        let s = try db.prepare("SELECT seq, t_ms, actor, kind, payload, prev_hash, hash FROM ledger WHERE workspace_id = ? ORDER BY seq").bind(ws.id)
        var prev = Self.genesis(ws), n = 0
        while try s.step() {
            n += 1
            let seq = s.int(0)
            let expected = Self.entryHash(prev: prev, seq: seq, workspace: ws.id, tms: Int64(s.int(1)), actor: s.string(2) ?? "",
                                          kind: s.string(3) ?? "", payload: s.string(4) ?? "")
            guard s.string(5) == prev, s.string(6) == expected else { return LedgerCheck(entries: n, brokenAt: seq, head: prev) }
            prev = expected
        }
        return LedgerCheck(entries: n, brokenAt: nil, head: prev)
    }

    /// The ledger as JSON lines with every hash, so anyone can check it without this app.
    public func exportLedger(_ ws: WorkspaceRecord) throws -> Data {
        let s = try db.prepare("SELECT seq, t_ms, actor, kind, payload, prev_hash, hash FROM ledger WHERE workspace_id = ? ORDER BY seq").bind(ws.id)
        var lines = [#"{"format":"ignitris-ledger-v1","workspace":"\#(ws.id)","snapshot_sha256":"\#(ws.snapshotSHA256)","genesis":"\#(Self.genesis(ws))","hash":"sha256(prev|seq|workspace|t_ms|actor|kind|payload)"}"#]
        let enc = JSONEncoder()
        enc.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        struct Line: Encodable { let seq: Int; let t_ms: Int; let actor: String; let kind: String; let payload: String; let prev: String; let hash: String }
        while try s.step() {
            let l = Line(seq: s.int(0), t_ms: s.int(1), actor: s.string(2) ?? "", kind: s.string(3) ?? "", payload: s.string(4) ?? "", prev: s.string(5) ?? "", hash: s.string(6) ?? "")
            lines.append(String(decoding: try enc.encode(l), as: UTF8.self))
        }
        return Data((lines.joined(separator: "\n") + "\n").utf8)
    }

    // MARK: Backups

    /// Copies the whole database to `directory` with SQLite's online backup, keeping the newest `keep` copies.
    @discardableResult
    public func backup(to directory: URL, keep: Int = 14, now: Date = Date()) throws -> URL {
        let fm = FileManager.default
        try fm.createDirectory(at: directory, withIntermediateDirectories: true)
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd-HHmmss"
        let dest = directory.appendingPathComponent("Ignitris-\(f.string(from: now)).sqlite")
        // Written under a name the pruning and once-a-day checks ignore, then renamed once verified, so a crash or
        // full disk mid-copy can't leave a truncated file that counts as today's backup or pushes a good one out.
        let partial = directory.appendingPathComponent(".partial-\(UUID().uuidString).sqlite")
        defer {
            for suffix in ["", "-wal", "-shm", "-journal"] {
                try? fm.removeItem(at: URL(fileURLWithPath: partial.path + suffix))
            }
        }
        try copyVerified(to: partial)
        if fm.fileExists(atPath: dest.path) { try fm.removeItem(at: dest) }
        try fm.moveItem(at: partial, to: dest)
        let old = try fm.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
            .filter { $0.lastPathComponent.hasPrefix("Ignitris-") && $0.pathExtension == "sqlite" }
            .sorted { $0.lastPathComponent > $1.lastPathComponent }
        for u in old.dropFirst(keep) { try? fm.removeItem(at: u) }
        return dest
    }

    private func copyVerified(to url: URL) throws {
        let target = try SQLite(path: url.path)
        guard let b = sqlite3_backup_init(target.handle, "main", db.handle, "main") else {
            throw StoreError(db: target.handle, code: sqlite3_errcode(target.handle))
        }
        let rc = sqlite3_backup_step(b, -1)
        sqlite3_backup_finish(b)
        guard rc == SQLITE_DONE else { throw StoreError(db: target.handle, code: rc) }
        // The copy inherits WAL mode from the live database; switch it back so it is one self-contained file
        // with no -wal/-shm sidecars for the rename to strand.
        try target.exec("PRAGMA journal_mode = DELETE")
        let check = try target.scalarString("PRAGMA integrity_check") ?? "no answer"
        guard check == "ok" else { throw StoreError(SQLITE_CORRUPT, "The backup failed its check: \(check)") }
    }

    /// Backs up once per calendar day. Failures are logged, not thrown: a missed backup must not block launch.
    public func backupIfDue(to directory: URL, now: Date = Date()) {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        let today = "Ignitris-\(f.string(from: now))"
        let existing = (try? FileManager.default.contentsOfDirectory(atPath: directory.path)) ?? []
        guard !existing.contains(where: { $0.hasPrefix(today) }) else { return }
        do {
            _ = try backup(to: directory, now: now)
        } catch {
            storeLog.error("Daily backup failed: \(String(describing: error), privacy: .public)")
        }
    }

    // MARK: Helpers

    public static func sha256(_ d: Data) -> String { SHA256.hash(data: d).map { String(format: "%02x", $0) }.joined() }

    /// Runs raw SQL. Only for the checks, which prove the database refuses to rewrite history.
    public func unsafeExecuteForChecks(_ sql: String) throws { try db.exec(sql) }
}
