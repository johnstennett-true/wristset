import Foundation
import SQLite3

enum AppGroup {
    /// Shared container so the watch complication can read the watch app's database.
    static let id = "group.com.example.workoutlogger"
}

enum DBError: LocalizedError {
    case open(String), prepare(String), step(String)
    var errorDescription: String? {
        switch self { case .open(let m), .prepare(let m), .step(let m): return m }
    }
}

private let SQLITE_TRANSIENT = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

/// Read access to one result row.
struct Row {
    let stmt: OpaquePointer
    func text(_ i: Int32) -> String { sqlite3_column_text(stmt, i).map { String(cString: $0) } ?? "" }
    func int(_ i: Int32) -> Int { Int(sqlite3_column_int64(stmt, i)) }
    func double(_ i: Int32) -> Double { sqlite3_column_double(stmt, i) }
    func bool(_ i: Int32) -> Bool { sqlite3_column_int(stmt, i) != 0 }
    func isNull(_ i: Int32) -> Bool { sqlite3_column_type(stmt, i) == SQLITE_NULL }
    func date(_ i: Int32) -> Date { Date(timeIntervalSince1970: double(i)) }
    func uuid(_ i: Int32) -> UUID { UUID(uuidString: text(i)) ?? UUID() }
    func optDouble(_ i: Int32) -> Double? { isNull(i) ? nil : double(i) }
    func optDate(_ i: Int32) -> Date? { isNull(i) ? nil : date(i) }
    func optUUID(_ i: Int32) -> UUID? { isNull(i) ? nil : UUID(uuidString: text(i)) }
}

/// Minimal, dependency-free SQLite wrapper (system libsqlite3). WAL mode, foreign keys on,
/// versioned migrations via PRAGMA user_version. Thread-safe via a recursive lock.
final class Database {
    static let shared = Database(url: Database.fileURL)

    private var db: OpaquePointer?
    private let lock = NSRecursiveLock()
    private(set) var openError: String?

    static var fileURL: URL {
        #if os(watchOS)
        if let c = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: AppGroup.id) {
            return c.appendingPathComponent("workouts.sqlite")
        }
        #endif
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("workouts.sqlite")
    }

    init(url: URL) {
        do {
            let flags = SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE | SQLITE_OPEN_FULLMUTEX
            guard sqlite3_open_v2(url.path, &db, flags, nil) == SQLITE_OK else {
                throw DBError.open(lastError)
            }
            try execScript("PRAGMA journal_mode = WAL; PRAGMA foreign_keys = ON; PRAGMA busy_timeout = 5000;")
            try migrate()
        } catch {
            openError = error.localizedDescription
        }
    }

    deinit { sqlite3_close(db) }

    private var lastError: String { db.map { String(cString: sqlite3_errmsg($0)) } ?? "unknown SQLite error" }

    // MARK: Core API

    func execScript(_ sql: String) throws {
        lock.lock(); defer { lock.unlock() }
        guard sqlite3_exec(db, sql, nil, nil, nil) == SQLITE_OK else { throw DBError.step(lastError) }
    }

    func run(_ sql: String, _ params: [Any?] = []) throws {
        lock.lock(); defer { lock.unlock() }
        let stmt = try prepare(sql, params)
        defer { sqlite3_finalize(stmt) }
        let rc = sqlite3_step(stmt)
        guard rc == SQLITE_DONE || rc == SQLITE_ROW else { throw DBError.step(lastError) }
    }

    func query<T>(_ sql: String, _ params: [Any?] = [], _ map: (Row) -> T) throws -> [T] {
        lock.lock(); defer { lock.unlock() }
        let stmt = try prepare(sql, params)
        defer { sqlite3_finalize(stmt) }
        var out: [T] = []
        while true {
            let rc = sqlite3_step(stmt)
            if rc == SQLITE_ROW { out.append(map(Row(stmt: stmt))) }
            else if rc == SQLITE_DONE { break }
            else { throw DBError.step(lastError) }
        }
        return out
    }

    func transaction(_ body: () throws -> Void) throws {
        lock.lock(); defer { lock.unlock() }
        try execScript("BEGIN IMMEDIATE")
        do { try body(); try execScript("COMMIT") }
        catch { try? execScript("ROLLBACK"); throw error }
    }

    private func prepare(_ sql: String, _ params: [Any?]) throws -> OpaquePointer {
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK, let s = stmt else {
            throw DBError.prepare("\(lastError) — \(sql)")
        }
        for (i, p) in params.enumerated() {
            let idx = Int32(i + 1)
            switch p {
            case nil: sqlite3_bind_null(s, idx)
            case let v as Bool: sqlite3_bind_int(s, idx, v ? 1 : 0)
            case let v as Int: sqlite3_bind_int64(s, idx, Int64(v))
            case let v as Double: sqlite3_bind_double(s, idx, v)
            case let v as String: sqlite3_bind_text(s, idx, v, -1, SQLITE_TRANSIENT)
            case let v as Date: sqlite3_bind_double(s, idx, v.timeIntervalSince1970)
            case let v as UUID: sqlite3_bind_text(s, idx, v.uuidString, -1, SQLITE_TRANSIENT)
            default: sqlite3_bind_null(s, idx)
            }
        }
        return s
    }

    // MARK: Migrations (append only; never edit a shipped entry)

    // BEGIN-SCHEMA-V1
    static let schemaV1 = """
    CREATE TABLE settings (key TEXT PRIMARY KEY, value TEXT NOT NULL);

    CREATE TABLE templates (
        id TEXT PRIMARY KEY, name TEXT NOT NULL, position INTEGER NOT NULL);

    CREATE TABLE template_exercises (
        id TEXT PRIMARY KEY,
        template_id TEXT NOT NULL REFERENCES templates(id) ON DELETE CASCADE,
        name TEXT NOT NULL, target_sets INTEGER NOT NULL, target_reps INTEGER NOT NULL,
        starting_weight_kg REAL NOT NULL, position INTEGER NOT NULL);

    CREATE TABLE sessions (
        id TEXT PRIMARY KEY, name TEXT NOT NULL,
        start_date REAL NOT NULL, end_date REAL,
        is_draft INTEGER NOT NULL DEFAULT 0,
        saved_to_health INTEGER NOT NULL DEFAULT 0,
        health_uuid TEXT, energy_kcal REAL, avg_heart_rate REAL,
        synced INTEGER NOT NULL DEFAULT 1);

    CREATE TABLE session_exercises (
        id TEXT NOT NULL,
        session_id TEXT NOT NULL REFERENCES sessions(id) ON DELETE CASCADE,
        name TEXT NOT NULL, target_sets INTEGER NOT NULL, target_reps INTEGER NOT NULL,
        starting_weight_kg REAL NOT NULL, position INTEGER NOT NULL,
        PRIMARY KEY (session_id, id));

    CREATE TABLE sets (
        id TEXT PRIMARY KEY,
        session_id TEXT NOT NULL REFERENCES sessions(id) ON DELETE CASCADE,
        exercise_name TEXT NOT NULL, reps INTEGER NOT NULL,
        weight_kg REAL NOT NULL, date REAL NOT NULL);

    CREATE INDEX idx_sessions_start ON sessions(is_draft, start_date DESC);
    CREATE INDEX idx_sets_session ON sets(session_id);
    CREATE INDEX idx_sets_exercise ON sets(exercise_name);
    """
    // END-SCHEMA-V1

    static let migrations: [String] = [schemaV1]

    private func migrate() throws {
        let version = try query("PRAGMA user_version") { $0.int(0) }.first ?? 0
        for (i, sql) in Self.migrations.enumerated() where i >= version {
            try transaction {
                try execScript(sql)
                try execScript("PRAGMA user_version = \(i + 1)")
            }
        }
    }
}
