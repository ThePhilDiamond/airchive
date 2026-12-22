import Foundation
import SQLite3

/// The saved history: one SQLite file, readable by this account only. Safe to call from any thread; every call is short.
final class HistoryStore {
    struct Failure: LocalizedError { let errorDescription: String?; var isDamage = false }

    static let firstRead: TimeInterval = 30 * 86_400    // how far back the first read looks; macOS keeps far less
    static let overlap: TimeInterval = 600              // each read starts this far before the last one began
    static let underWay: TimeInterval = 86_400          // a transfer not seen to end is read again for this long
    static let promised: TimeInterval = 3 * 86_400      // how long macOS says it keeps these lines

    private let file, damaged: URL
    private var writer, reader: Database!               // two, so showing the history never waits for a save
    private let writing = DispatchQueue(label: "Airchive.HistoryStore.write"), reading = DispatchQueue(label: "Airchive.HistoryStore.read")
    private var opened = 0                              // how many times; changes only with both queues held

    static var defaultFolder: URL {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/Airchive", isDirectory: true)
    }

    init(folder: URL) throws {
        file = folder.appendingPathComponent("history.sqlite")
        damaged = folder.appendingPathComponent("history-damaged.sqlite")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        try Self.setPermissions(folder, 0o700)
        do { try open() } catch let e as Failure where e.isDamage { try recoverFromDamage() }
    }

    private func open() throws {
        if !FileManager.default.fileExists(atPath: file.path) { FileManager.default.createFile(atPath: file.path, contents: nil, attributes: [.posixPermissions: 0o600]) }
        try Self.setPermissions(file, 0o600)
        let w = try Database(file, wait: 1000)
        try w.run("PRAGMA secure_delete = ON")          // cleared rows are overwritten, not only unlinked
        let version = try w.query("PRAGMA user_version") { $0.integer(0) }.first ?? 0
        guard version <= 3 else { throw Failure(errorDescription: "The history was saved by a newer version of Airchive.") }
        if version < 3 {                                // only then, so a history that cannot be changed can still be shown
            try w.transaction {
            try w.run("""
                CREATE TABLE IF NOT EXISTS transfer (id TEXT PRIMARY KEY, direction TEXT NOT NULL, start INTEGER NOT NULL, finish INTEGER,
                    outcome TEXT NOT NULL, files INTEGER, links INTEGER, name TEXT, model TEXT, size INTEGER, contact TEXT, items TEXT, device TEXT);
                CREATE INDEX IF NOT EXISTS byStart ON transfer (direction, start);
                CREATE TABLE IF NOT EXISTS gap (start INTEGER NOT NULL, finish INTEGER NOT NULL);
                CREATE TABLE IF NOT EXISTS mark (key TEXT PRIMARY KEY, at INTEGER NOT NULL);
                """)
            // Added in version 3.
            if try !w.query("PRAGMA table_info(transfer)", [], { $0.text(1) }).contains("device") { try w.run("ALTER TABLE transfer ADD COLUMN device TEXT") }
            // Saved rows gain their device only from lines read again, so the next read goes back as far as the log holds.
            try w.run("INSERT OR REPLACE INTO mark VALUES ('reread', 0)")
            try w.run("PRAGMA user_version = 3")
            }
        }
        let r = try Database(file, wait: 250)
        try r.run("PRAGMA query_only = ON")
        (writer, reader, opened) = (w, r, opened + 1)
    }

    private static func setPermissions(_ url: URL, _ mode: Int) throws {
        let now = try FileManager.default.attributesOfItem(atPath: url.path)[.posixPermissions] as? Int
        if now != mode { try FileManager.default.setAttributes([.posixPermissions: mode], ofItemAtPath: url.path) }
    }

    // MARK: A damaged file

    /// Runs `body` on a queue. If the file proves damaged, mends it and tries once more.
    private func runRepairingIfDamaged<T>(_ queue: DispatchQueue, _ body: () throws -> T) throws -> T {
        var seen = 0
        do {
            return try queue.sync { seen = opened; return try body() }
        } catch let e as Failure where e.isDamage {
            try writing.sync { if opened == seen { try reading.sync { try recoverFromDamage() } } }
            return try queue.sync { try body() }
        }
    }

    /// Sets the file aside and starts another with every row that can still be read, from either end.
    private func recoverFromDamage() throws {
        var rows: [String: TransferRecord] = [:], marks: [String: Date] = [:]
        let old = try? Database(file, wait: 1000)
        for order in ["ASC", "DESC"] {
            try? old?.forEachRow("\(Self.columns) ORDER BY rowid \(order)", []) { let r = Self.recordFromRow($0); rows[r.id] = r }
        }
        let now = Date()
        let hasMarks = (try? old?.forEachRow("SELECT key, at FROM mark", []) { marks[$0.text(0) ?? ""] = Date(logMicroseconds: $0.integer(1)) }) != nil
        if !hasMarks { marks = ["cleared": now] }       // Clear may have been used; what it removed must not be read back in
        for end in ["", "-journal"] where FileManager.default.fileExists(atPath: file.path + end) {
            try? FileManager.default.removeItem(atPath: damaged.path + end)
            try FileManager.default.moveItem(atPath: file.path + end, toPath: damaged.path + end)
        }
        try? FileManager.default.removeItem(atPath: damaged.path + "-journal")
        try open()
        try writer.transaction {
            for r in rows.values { try insert(r) }
            for (key, at) in marks { try setMark(key, at) }
            try writer.query("INSERT INTO gap VALUES (?,?)", [Self.yearBefore(now).logMicroseconds, now.logMicroseconds]) { _ in }
        }
    }

    // MARK: Reading it

    /// Newest first.
    func rows(_ direction: TransferDirection) throws -> [TransferRecord] {
        try runRepairingIfDamaged(reading) { try reader.query("\(Self.columns) WHERE direction = ? ORDER BY start DESC, id", [direction.rawValue], Self.recordFromRow) }
    }

    /// Spans when macOS had already dropped its log before it was read, newest first. Transfers then may be missing.
    func gaps() throws -> [DateInterval] {
        try runRepairingIfDamaged(reading) {
            try reader.query("SELECT start, finish FROM gap WHERE finish >= start ORDER BY start DESC") {
                DateInterval(start: Date(logMicroseconds: $0.integer(0)), end: Date(logMicroseconds: $0.integer(1)))
            }
        }
    }

    /// Whether a saved transfer may still be under way: not seen to end, and begun within the day.
    func isUnderWay(now: Date) throws -> Bool {
        try runRepairingIfDamaged(reading) { try !reader.query("SELECT 1 FROM transfer WHERE finish IS NULL AND start > ? LIMIT 1", [(now - Self.underWay).logMicroseconds]) { _ in true }.isEmpty }
    }

    func lastRead() throws -> Date? { try runRepairingIfDamaged(reading) { try readMark("lastRead", reader) } }

    /// Where the next read of the log should begin: before the last one began, before any transfer still under way, and
    /// at the newest line already seen, whose absence then means macOS has dropped it. Never partway through a transfer,
    /// whose lines could then be taken for another's.
    func nextReadStart(now: Date) throws -> Date {
        try runRepairingIfDamaged(writing) {
            // A last read later than now was by a wrong clock, so when it was is not known.
            guard let last = try readMark("lastRead", writer), last <= now else { return now - Self.firstRead }
            var from = last - Self.overlap
            func earliestStart(_ rest: String, _ values: [Any?]) throws -> Date? {
                try writer.query("SELECT MIN(start) FROM transfer WHERE " + rest, values) { $0.optionalInteger(0) }.first?.map { Date(logMicroseconds: $0) - 60 }
            }
            if let w = try earliestStart("finish IS NULL AND start > ?", [(now - Self.underWay).logMicroseconds]) { from = min(from, w) }
            if let line = try readMark("lastLine", writer) { from = min(from, line) }
            if try readMark("reread", writer) != nil { from = min(from, now - Self.firstRead) }
            while let w = try earliestStart("start < ? AND finish >= ?", [from.logMicroseconds, from.logMicroseconds]) { from = w }
            return from
        }
    }

    // MARK: Changing it

    /// Adds what a read found. `lines` are the times of every line it saw. True if any saved row or gap changed.
    @discardableResult
    func save(_ found: [TransferRecord], lines: [Int64], readBegan: Date, now: Date) throws -> Bool {
        try runRepairingIfDamaged(writing) {
            try writer.transaction {
                var changed = false
                let cleared = try readMark("cleared", writer)?.logMicroseconds ?? .min
                let last = try readMark("lastRead", writer)
                let oldest = Self.yearBefore(now).logMicroseconds
                for new in found where new.start.logMicroseconds > cleared && new.start.logMicroseconds >= oldest {
                    let old = try writer.query("\(Self.columns) WHERE id = ?", [new.id], Self.recordFromRow).first
                    let row = old?.updated(with: new) ?? new
                    guard row != old else { continue }
                    try insert(row)
                    changed = true
                }
                // A clock set far ahead by mistake must not cost the history. If it is right, the next read drops what is old.
                if last.map({ now.timeIntervalSince($0) < 60 * 86_400 }) ?? true {
                    try writer.query("DELETE FROM transfer WHERE start < ?", [oldest]) { _ in }
                    changed = changed || writer.changes > 0
                    try writer.query("DELETE FROM gap WHERE finish < ?", [oldest]) { _ in }
                    changed = changed || writer.changes > 0
                    let aside = (try? FileManager.default.attributesOfItem(atPath: damaged.path))?[.modificationDate] as? Date
                    if let aside, aside.logMicroseconds < oldest { try FileManager.default.removeItem(at: damaged) }
                }
                if let last, let missed = Self.gapEnd(since: last.logMicroseconds, seen: try readMark("lastLine", writer)?.logMicroseconds, lines: lines, now: readBegan.logMicroseconds) {
                    let from = max(last.logMicroseconds, cleared)
                    if missed > from { try writer.query("INSERT INTO gap VALUES (?,?)", [from, missed]) { _ in }; changed = true }
                }
                if let line = lines.max() { try setMark("lastLine", Date(logMicroseconds: line)) } else { try writer.run("DELETE FROM mark WHERE key = 'lastLine'") }
                try setMark("lastRead", readBegan)
                try writer.run("DELETE FROM mark WHERE key = 'reread'")
                return changed
            }
        }
    }

    /// Where the log becomes whole again, if macOS has dropped any of it since the last read; nil if it has not. `seen` is
    /// the newest line of that read, and each read begins early enough to see it again. If it is gone, macOS has dropped
    /// its log past there: early if it is still within its promised time, and later lines with it if the last read is not.
    static func gapEnd(since last: Int64, seen: Int64?, lines: [Int64], now: Int64) -> Int64? {
        let promised = now - Int64(Self.promised * 1e6)
        if let seen, lines.contains(seen) || (seen <= promised && last >= promised) { return nil }
        if seen == nil, last >= promised { return nil }
        // A few lines outlive the rest, so one from before the promised time does not mean the others are there.
        return max(lines.filter { $0 > last }.min() ?? now, promised)
    }

    /// Removes every row. Transfers that began before now are never read back in.
    func clear(now: Date) throws {
        try runRepairingIfDamaged(writing) {
            try writer.transaction {
                let newest = try writer.query("SELECT MAX(start) FROM transfer") { $0.optionalInteger(0) }.first ?? nil     // later than now if the clock was set back
                let mark = [now, try readMark("cleared", writer), newest.map { Date(logMicroseconds: $0) }].compactMap { $0 }.max()!
                try writer.run("DELETE FROM transfer; DELETE FROM gap")
                try setMark("cleared", mark)
            }
            try? writer.run("VACUUM")
            if FileManager.default.fileExists(atPath: damaged.path) { try FileManager.default.removeItem(at: damaged) }
        }
    }

    static func yearBefore(_ now: Date) -> Date { Calendar(identifier: .gregorian).date(byAdding: .year, value: -1, to: now)! }

    // MARK: Files, with each run of files in one folder naming it once

    private struct Pack: Codable { var f: String?; var n: [String] }

    static func encodeFiles(_ files: [TransferFile]) -> String? {
        var packs: [Pack] = []
        for file in files {
            if let last = packs.indices.last, packs[last].f == file.folder { packs[last].n.append(file.name) } else { packs.append(Pack(f: file.folder, n: [file.name])) }
        }
        return packs.isEmpty ? nil : (try? JSONEncoder().encode(packs)).map { String(decoding: $0, as: UTF8.self) }
    }

    static func decodeFiles(_ s: String?) -> [TransferFile] {
        guard let s, let packs = try? JSONDecoder().decode([Pack].self, from: Data(s.utf8)) else { return [] }
        return packs.flatMap { p in p.n.map { TransferFile(name: $0, folder: p.f) } }
    }

    // MARK: Rows

    private static let columns = "SELECT id, direction, start, finish, outcome, files, links, name, model, size, contact, items, device FROM transfer"

    private static func recordFromRow(_ c: Database.Row) -> TransferRecord {
        var r = TransferRecord(id: c.text(0) ?? "", direction: TransferDirection(rawValue: c.text(1) ?? "") ?? .sent, start: Date(logMicroseconds: c.integer(2)))
        r.end = c.optionalInteger(3).map { Date(logMicroseconds: $0) }
        r.outcome = TransferOutcome(rawValue: c.text(4) ?? "") ?? .unknown
        r.fileCount = c.optionalInteger(5).map { Int($0) }
        r.linkCount = c.optionalInteger(6).map { Int($0) }
        r.name = c.text(7); r.model = c.text(8); r.size = c.optionalInteger(9); r.contactID = c.text(10); r.deviceID = c.text(12)
        r.files = decodeFiles(c.text(11))
        return r
    }

    private func insert(_ row: TransferRecord) throws {
        try writer.query("INSERT OR REPLACE INTO transfer VALUES (?,?,?,?,?,?,?,?,?,?,?,?,?)",
                         [row.id, row.direction.rawValue, row.start.logMicroseconds, row.end?.logMicroseconds, row.outcome.rawValue,
                          row.fileCount, row.linkCount, row.name, row.model, row.size, row.contactID, Self.encodeFiles(row.files), row.deviceID]) { _ in }
    }

    private func readMark(_ key: String, _ from: Database) throws -> Date? {
        try from.query("SELECT at FROM mark WHERE key = ?", [key]) { Date(logMicroseconds: $0.integer(0)) }.first
    }

    private func setMark(_ key: String, _ at: Date) throws {
        try writer.query("INSERT OR REPLACE INTO mark VALUES (?,?)", [key, at.logMicroseconds]) { _ in }
    }
}

/// One connection to an SQLite file. Not safe to use from two threads at once.
private final class Database {
    struct Row {
        let s: OpaquePointer
        func integer(_ i: Int32) -> Int64 { sqlite3_column_int64(s, i) }
        func optionalInteger(_ i: Int32) -> Int64? { sqlite3_column_type(s, i) == SQLITE_NULL ? nil : integer(i) }
        func text(_ i: Int32) -> String? { sqlite3_column_text(s, i).map { String(cString: $0) } }
    }

    private var db: OpaquePointer?

    /// `wait`: how many milliseconds to wait for another process that has the file.
    init(_ file: URL, wait: Int32) throws {
        try throwIfFailed(sqlite3_open_v2(file.path, &db, SQLITE_OPEN_READWRITE, nil))
        sqlite3_busy_timeout(db, wait)
    }

    deinit { sqlite3_close_v2(db) }

    var changes: Int32 { sqlite3_changes(db) }

    func transaction<T>(_ body: () throws -> T) throws -> T {
        try run("BEGIN IMMEDIATE")
        do {
            let v = try body()
            try run("COMMIT")
            return v
        } catch {
            try? run("ROLLBACK")
            throw error
        }
    }

    func run(_ sql: String) throws { try throwIfFailed(sqlite3_exec(db, sql, nil, nil, nil)) }

    @discardableResult
    func query<T>(_ sql: String, _ values: [Any?] = [], _ read: (Row) -> T) throws -> [T] {
        var out: [T] = []
        try forEachRow(sql, values) { out.append(read($0)) }
        return out
    }

    func forEachRow(_ sql: String, _ values: [Any?], _ body: (Row) -> Void) throws {
        var s: OpaquePointer?
        try throwIfFailed(sqlite3_prepare_v2(db, sql, -1, &s, nil))
        defer { sqlite3_finalize(s) }
        for (n, v) in values.enumerated() {
            let i = Int32(n + 1)
            switch v {
            case let t as String: try throwIfFailed(sqlite3_bind_text(s, i, t, -1, unsafeBitCast(-1, to: sqlite3_destructor_type.self)))
            case let x as Int64: try throwIfFailed(sqlite3_bind_int64(s, i, x))
            case let x as Int: try throwIfFailed(sqlite3_bind_int64(s, i, Int64(x)))
            default: try throwIfFailed(sqlite3_bind_null(s, i))
            }
        }
        while true {
            let step = sqlite3_step(s)
            if step == SQLITE_DONE { return }
            guard step == SQLITE_ROW else { return try throwIfFailed(step) }
            body(Row(s: s!))
        }
    }

    private func throwIfFailed(_ code: Int32) throws {
        guard code != SQLITE_OK else { return }
        throw HistoryStore.Failure(errorDescription: "The history could not be opened or saved: \(String(cString: sqlite3_errmsg(db))) (\(code)).",
                                   isDamage: code == SQLITE_CORRUPT || code == SQLITE_NOTADB)
    }
}
