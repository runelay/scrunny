import CryptoKit
import Darwin
import Foundation
import SQLite3

final class LibrarySearchIndex {
    private struct Record {
        let revision: Double
        let created: Double
        let bytes: Int64
        let video: Bool
        let folder: String?
        let app: String
        var indexed: Bool
        var pendingChange: timespec?

        init(_ item: CaptureItem) {
            revision = item.revision
            created = item.createdAt.timeIntervalSinceReferenceDate
            bytes = item.bytes
            video = item.isVideo
            folder = item.folder
            if let name = item.appName, let bundle = item.appBundleID {
                app = name + " " + bundle
            } else {
                app = item.appName ?? item.appBundleID ?? ""
            }
            indexed = false
        }

        init(_ row: OpaquePointer) {
            revision = sqlite3_column_double(row, 1)
            created = sqlite3_column_double(row, 2)
            bytes = sqlite3_column_int64(row, 3)
            video = sqlite3_column_int(row, 4) != 0
            folder = sqlite3_column_text(row, 5).map { String(cString: $0) }
            app = String(cString: sqlite3_column_text(row, 6))
            indexed = sqlite3_column_int(row, 7) != 0
        }

        func label(for url: URL) -> String {
            let name = url.deletingPathExtension().lastPathComponent
            let date = Format.date(Date(timeIntervalSinceReferenceDate: created))
            return LibrarySearchIndex.normalize([name, folder ?? "", app, date].joined(separator: " "))
        }
    }

    private struct DateContext: Equatable {
        let day: Double
        let locale: String

        init(_ startOfDay: Date) {
            day = startOfDay.timeIntervalSinceReferenceDate
            locale = "\(L10n.locale.identifier)/\(TimeZone.current.identifier)"
        }

        init(_ row: OpaquePointer) {
            day = sqlite3_column_double(row, 0)
            locale = String(cString: sqlite3_column_text(row, 1))
        }
    }

    private let root: URL
    private var database: Database?
    private var records: [String: Record] = [:]
    private var context: DateContext?

    init(root: URL) {
        self.root = root
    }

    func synchronize(_ items: [CaptureItem], disk: LibraryDisk) throws -> [URL] {
        let db = try connection()
        do {
            return try synchronize(items, disk: disk, db: db)
        } catch let error as Failure where !db.inMemory {
            if error.corrupt { discardCache() }
            let fallback = try Database(path: ":memory:")
            database = fallback
            records.removeAll()
            context = nil
            return try synchronize(items, disk: disk, db: fallback)
        }
    }

    private func synchronize(_ items: [CaptureItem], disk: LibraryDisk, db: Database) throws -> [URL] {
        let now = DateContext(Calendar.current.startOfDay(for: Date()))
        var next = [String: Record]()
        next.reserveCapacity(items.count)
        var pending: [URL] = []
        try db.transaction {
            for item in items {
                let old = records[item.id]
                var record = Record(item)
                let changed = old?.revision != record.revision || old?.video != record.video
                record.indexed = old?.indexed == true
                var read = !record.video && (changed || (!record.indexed && old?.bytes != record.bytes))
                if !record.video && (read || !record.indexed) {
                    var info = stat()
                    if lstat(LibraryDisk.metadata(in: item.url).path, &info) == 0 {
                        record.pendingChange = info.st_ctimespec
                        let previous = old?.pendingChange
                        read = read || previous?.tv_sec != info.st_ctimespec.tv_sec || previous?.tv_nsec != info.st_ctimespec.tv_nsec
                    }
                }
                let text = read ? autoreleasepool { disk.readMetadata(at: item.url)?.text } : nil
                if read || record.video { record.indexed = text != nil }
                if record.indexed { record.pendingChange = nil }
                if !record.video && !record.indexed { pending.append(item.url) }
                let relabel = old?.created != record.created || old?.folder != record.folder || old?.app != record.app
                if relabel || changed || old?.indexed != record.indexed {
                    let label = record.label(for: item.url)
                    try db.run("""
                        INSERT INTO captures(id, revision, created, bytes, video, folder, app, label, pairs, ocr)
                        VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                        ON CONFLICT(id) DO UPDATE SET
                            revision=excluded.revision, created=excluded.created, bytes=excluded.bytes,
                            video=excluded.video, folder=excluded.folder, app=excluded.app,
                            label=excluded.label, pairs=excluded.pairs,
                            ocr=CASE WHEN ? THEN excluded.ocr ELSE captures.ocr END
                        """, [
                            .text(item.id), .real(record.revision), .real(record.created), .integer(record.bytes),
                            .integer(record.video ? 1 : 0), .text(record.folder), .text(record.app),
                            .text(label), .text(Self.fragments(label, shortOnly: db.trigrams)), .text(text.map(Self.normalize)),
                            .integer(read || record.video ? 1 : 0)
                        ])
                } else if old?.bytes != record.bytes {
                    try db.run("UPDATE captures SET bytes = ? WHERE id = ?", [.integer(record.bytes), .text(item.id)])
                }
                next[item.id] = record
            }
            for id in records.keys where next[id] == nil {
                try db.run("DELETE FROM captures WHERE id = ?", [.text(id)])
            }
            try refreshDates(now, in: next, db: db)
        }
        records = next
        context = now
        return pending
    }

    func updateText(_ text: String, at url: URL) throws {
        let db = try connection()
        let id = url.path
        guard let record = records[id], !record.video else { return }
        try db.run("UPDATE captures SET ocr = ?1 WHERE id = ?2 AND ocr IS NOT ?1", [.text(Self.normalize(text)), .text(id)])
        records[id]?.indexed = true
        records[id]?.pendingChange = nil
    }

    func search(_ query: String, section: LibrarySection, filter: MediaFilter, sort: SortOrder, startOfDay: Date) throws -> [String] {
        let db = try connection()
        let now = DateContext(startOfDay)
        if context != now {
            try db.transaction { try refreshDates(now, in: records, db: db) }
            context = now
        }
        var clauses: [String] = []
        var parameters: [Value] = []
        var prefixes: [String] = []
        var fragments: [String] = []
        let terms = Self.normalize(query).split(separator: " ")
        if terms.isEmpty && !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return [] }
        for term in Set(terms) {
            let quoted = "\"\(term.replacingOccurrences(of: "\"", with: "\"\""))\""
            if db.trigrams && term.unicodeScalars.count >= 3 {
                fragments.append(quoted)
            } else {
                prefixes.append(quoted + "*")
            }
        }
        if !fragments.isEmpty {
            clauses.append("rowid IN (SELECT rowid FROM fragments WHERE fragments MATCH ?)")
            parameters.append(.text(fragments.joined(separator: " AND ")))
        }
        if !prefixes.isEmpty {
            clauses.append("rowid IN (SELECT rowid FROM words WHERE words MATCH ?)")
            parameters.append(.text(prefixes.joined(separator: " AND ")))
        }
        switch section {
        case .exports: return []
        case .all: break
        case .today:
            clauses.append("created >= ?")
            parameters.append(.real(now.day))
        case .unfiled:
            clauses.append("folder IS NULL")
        case .folder(let path):
            clauses.append("(folder = ? OR (folder >= ? AND folder < ?))")
            parameters += [.text(path), .text(path + "/"), .text(path + "0")]
        }
        switch filter {
        case .all: break
        case .images: clauses.append("video = 0")
        case .videos: clauses.append("video = 1")
        }
        let order: String
        switch sort {
        case .newest: order = "created DESC, id DESC"
        case .oldest: order = "created ASC, id ASC"
        case .largest: order = "bytes DESC, id DESC"
        }
        let predicate = clauses.isEmpty ? "" : " WHERE " + clauses.joined(separator: " AND ")
        func matches() throws -> [String] {
            var ids: [String] = []
            try db.run("SELECT id FROM captures\(predicate) ORDER BY \(order)", parameters) { row in
                ids.append(String(cString: sqlite3_column_text(row, 0)))
            }
            return ids
        }
        do {
            return try matches()
        } catch let error as Failure where error.corrupt {
            try db.transaction {
                try db.run("INSERT INTO words(words) VALUES('rebuild')")
                if db.trigrams { try db.run("INSERT INTO fragments(fragments) VALUES('rebuild')") }
            }
            return try matches()
        }
    }

    private func refreshDates(_ now: DateContext, in entries: [String: Record], db: Database) throws {
        guard context != now else { return }
        if let old = context {
            let threshold = old.locale == now.locale ? min(old.day, now.day) - 2 * 86400 : -Double.infinity
            for (id, record) in entries where record.created >= threshold {
                let label = record.label(for: URL(fileURLWithPath: id, isDirectory: true))
                try db.run("UPDATE captures SET label = ?1, pairs = ?2 WHERE id = ?3 AND label != ?1",
                           [.text(label), .text(Self.fragments(label, shortOnly: db.trigrams)), .text(id)])
            }
        }
        try db.run("INSERT OR REPLACE INTO date_context(rowid, day, locale) VALUES (1, ?, ?)", [.real(now.day), .text(now.locale)])
    }

    private static func normalize(_ value: String) -> String {
        let folded = value.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
        return folded.split { !$0.isLetter && !$0.isNumber }.joined(separator: " ")
    }

    private static func fragments(_ label: String, shortOnly: Bool) -> String {
        var unique = Set<Substring>()
        var fragments = [Substring]()
        for word in label.split(separator: " ") {
            var rest = word.dropFirst()
            while !rest.isEmpty {
                let fragment = shortOnly ? rest.prefix(2) : rest
                if unique.insert(fragment).inserted { fragments.append(fragment) }
                rest = rest.dropFirst()
            }
        }
        return fragments.joined(separator: " ")
    }

    private lazy var cachePath: String? = {
        let files = FileManager.default
        guard let base = files.urls(for: .cachesDirectory, in: .userDomainMask).first else { return nil }
        do {
            try files.createDirectory(at: base, withIntermediateDirectories: true)
            guard let resolved = realpath(base.path, nil) else { return nil }
            defer { free(resolved) }
            let directory = String(cString: resolved) + "/com.andersonbr.scrunny/LibrarySearch"
            try files.createDirectory(atPath: directory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
            let digest = SHA256.hash(data: Data(root.standardizedFileURL.path.utf8))
            let key = digest.map { String(format: "%02x", $0) }.joined()
            return directory + "/v1-\(key).sqlite"
        } catch {
            return nil
        }
    }()

    private func discardCache() {
        guard let path = cachePath else { return }
        for suffix in ["", "-wal", "-shm", "-journal"] {
            unlink(path + suffix)
        }
    }

    private func connection() throws -> Database {
        if let database { return database }
        if let cachePath {
            do {
                let db = try Database(path: cachePath)
                try db.run("SELECT id, revision, created, bytes, video, folder, app, ocr IS NOT NULL FROM captures") { row in
                    self.records[String(cString: sqlite3_column_text(row, 0))] = Record(row)
                }
                try db.run("SELECT day, locale FROM date_context WHERE rowid = 1") { self.context = DateContext($0) }
                database = db
                return db
            } catch {
                records.removeAll()
                context = nil
                if (error as? Failure)?.corrupt == true { discardCache() }
            }
        }
        let db = try Database(path: ":memory:")
        database = db
        return db
    }

    private enum Value {
        case text(String?)
        case real(Double)
        case integer(Int64)
    }

    private struct Failure: Error {
        let code: Int32
        var corrupt: Bool { code & 255 == SQLITE_CORRUPT || code & 255 == SQLITE_NOTADB }
    }

    private final class Database {
        private let handle: OpaquePointer
        private var statements: [String: OpaquePointer] = [:]
        let inMemory: Bool
        private(set) var trigrams = false

        init(path: String) throws {
            inMemory = path == ":memory:"
            var db: OpaquePointer?
            let flags = SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE | SQLITE_OPEN_NOMUTEX | SQLITE_OPEN_NOFOLLOW
            let status = sqlite3_open_v2(path, &db, flags, nil)
            guard status == SQLITE_OK, let db else {
                sqlite3_close(db)
                throw Failure(code: status)
            }
            handle = db
            sqlite3_busy_timeout(db, 1000)
            try execute("PRAGMA journal_mode=WAL; PRAGMA synchronous=NORMAL; PRAGMA temp_store=MEMORY;")
            try transaction {
                try execute("""
                    CREATE TABLE IF NOT EXISTS captures(
                        rowid INTEGER PRIMARY KEY, id TEXT NOT NULL UNIQUE, revision REAL NOT NULL,
                        created REAL NOT NULL, bytes INTEGER NOT NULL, video INTEGER NOT NULL,
                        folder TEXT, app TEXT NOT NULL, label TEXT NOT NULL, pairs TEXT NOT NULL, ocr TEXT
                    );
                    CREATE INDEX IF NOT EXISTS by_date ON captures(created, id);
                    CREATE INDEX IF NOT EXISTS by_size ON captures(bytes, id);
                    CREATE INDEX IF NOT EXISTS by_folder ON captures(folder);
                    CREATE TABLE IF NOT EXISTS date_context(day REAL NOT NULL, locale TEXT NOT NULL);
                    """)
                try createIndex("words", columns: ["label", "ocr", "pairs"],
                                options: "tokenize='unicode61 remove_diacritics 2', prefix='1 2', detail=none")
                do {
                    try createIndex("fragments", columns: ["label", "ocr"], options: "tokenize='trigram'")
                    trigrams = true
                } catch let error as Failure where error.code == SQLITE_ERROR && String(cString: sqlite3_errmsg(handle)).contains("tokenizer") {
                    trigrams = false
                }
            }
        }

        deinit {
            for statement in statements.values { sqlite3_finalize(statement) }
            sqlite3_close(handle)
        }

        private func createIndex(_ name: String, columns: [String], options: String) throws {
            var needsRebuild = false
            try run("""
                SELECT 1 WHERE NOT EXISTS (SELECT 1 FROM sqlite_schema WHERE type='table' AND name=?)
                    AND EXISTS (SELECT 1 FROM captures)
                """, [.text(name)]) { _ in needsRebuild = true }
            let fields = columns.joined(separator: ", ")
            let old = columns.map { "old." + $0 }.joined(separator: ", ")
            let new = columns.map { "new." + $0 }.joined(separator: ", ")
            let changed = columns.map { "old.\($0) IS NOT new.\($0)" }.joined(separator: " OR ")
            let insert = "INSERT INTO \(name)(rowid, \(fields)) VALUES(new.rowid, \(new));"
            let remove = "INSERT INTO \(name)(\(name), rowid, \(fields)) VALUES('delete', old.rowid, \(old));"
            try execute("""
                CREATE VIRTUAL TABLE IF NOT EXISTS \(name) USING fts5(\(fields), content='captures', columnsize=0, \(options));
                CREATE TRIGGER IF NOT EXISTS \(name)_insert AFTER INSERT ON captures BEGIN \(insert) END;
                CREATE TRIGGER IF NOT EXISTS \(name)_delete AFTER DELETE ON captures BEGIN \(remove) END;
                CREATE TRIGGER IF NOT EXISTS \(name)_update AFTER UPDATE OF \(fields) ON captures
                WHEN \(changed) BEGIN \(remove) \(insert) END;
                """)
            if needsRebuild { try run("INSERT INTO \(name)(\(name)) VALUES('rebuild')") }
        }

        func transaction(_ body: () throws -> Void) throws {
            try run("BEGIN")
            do {
                try body()
                try run("COMMIT")
            } catch {
                try? run("ROLLBACK")
                throw error
            }
        }

        private func execute(_ sql: String) throws {
            let code = sqlite3_exec(handle, sql, nil, nil, nil)
            guard code == SQLITE_OK else { throw Failure(code: code) }
        }

        func run(_ sql: String, _ values: [Value] = [], row: ((OpaquePointer) -> Void)? = nil) throws {
            let statement: OpaquePointer
            if let cached = statements[sql] {
                statement = cached
            } else {
                var prepared: OpaquePointer?
                let status = sqlite3_prepare_v2(handle, sql, -1, &prepared, nil)
                guard status == SQLITE_OK, let prepared else { throw Failure(code: status) }
                statements[sql] = prepared
                statement = prepared
            }
            defer {
                sqlite3_reset(statement)
                sqlite3_clear_bindings(statement)
            }
            for (offset, value) in values.enumerated() {
                let index = Int32(offset + 1)
                let status: Int32
                switch value {
                case .text(let string?):
                    status = sqlite3_bind_text(statement, index, string, -1, unsafeBitCast(-1, to: sqlite3_destructor_type.self))
                case .text(nil): status = sqlite3_bind_null(statement, index)
                case .real(let number): status = sqlite3_bind_double(statement, index, number)
                case .integer(let number): status = sqlite3_bind_int64(statement, index, number)
                }
                guard status == SQLITE_OK else { throw Failure(code: status) }
            }
            while true {
                let status = sqlite3_step(statement)
                if status == SQLITE_DONE { return }
                guard status == SQLITE_ROW else { throw Failure(code: status) }
                row?(statement)
            }
        }
    }
}
