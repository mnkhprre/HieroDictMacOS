import Foundation
import SQLite3

/// Thread-safe: every access to `db` goes through the serial `queue`.
final class SQLiteDatabaseStore: @unchecked Sendable {
    private let queue = DispatchQueue(label: "net.ultramagic.hierodict.sqlite", qos: .userInitiated)
    private var db: OpaquePointer?
    private let transientDestructor = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

    init() throws {
        let dbURL = try Self.resolveWritableDatabaseURL()
        var handle: OpaquePointer?
        let flags = SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE | SQLITE_OPEN_FULLMUTEX
        if sqlite3_open_v2(dbURL.path, &handle, flags, nil) != SQLITE_OK {
            let msg = handle.flatMap { String(cString: sqlite3_errmsg($0)) } ?? "Unable to open SQLite database."
            if let handle { sqlite3_close_v2(handle) }
            throw NSError(domain: "HieroDict.SQLite", code: 1, userInfo: [NSLocalizedDescriptionKey: msg])
        }
        self.db = handle
        sqlite3_busy_timeout(handle, 3000)
        sqlite3_exec(handle, "PRAGMA journal_mode=WAL; PRAGMA synchronous=NORMAL; PRAGMA temp_store=MEMORY; PRAGMA cache_size=-4000;", nil, nil, nil)
        ensureCustomStacksTable()
        ensureFlashStatsTable()
        ensureFlashStreakTables()
    }

    deinit {
        queue.sync {
            if let db {
                sqlite3_close_v2(db)
                self.db = nil
            }
        }
    }

    // The helpers below open the database READWRITE even though they only read: the file is in
    // WAL mode, and a read-only connection cannot query a WAL database whose -shm file is absent
    // (e.g. after a clean shutdown). That used to make a valid database look corrupt, so an
    // upgrade replaced it with a fresh copy and silently dropped the user's data.
    private static func isValidDatabase(at url: URL) -> Bool {
        let fm = FileManager.default
        guard fm.fileExists(atPath: url.path),
              let attrs = try? fm.attributesOfItem(atPath: url.path),
              let size = attrs[.size] as? NSNumber,
              size.int64Value > 1024 else {
            return false
        }
        var handle: OpaquePointer?
        guard sqlite3_open_v2(url.path, &handle, SQLITE_OPEN_READWRITE, nil) == SQLITE_OK, let handle else {
            if let handle { sqlite3_close_v2(handle) }
            return false
        }
        defer { sqlite3_close_v2(handle) }

        var stmt: OpaquePointer?
        defer { sqlite3_finalize(stmt) }
        let checkSQL = "SELECT count(*) FROM sqlite_master WHERE type='table' AND name IN ('entries', 'gardiner_signs', 'gardiner_categories')"
        guard sqlite3_prepare_v2(handle, checkSQL, -1, &stmt, nil) == SQLITE_OK,
              sqlite3_step(stmt) == SQLITE_ROW else {
            return false
        }
        return sqlite3_column_int(stmt, 0) == 3
    }

    private static let bundledDbVersion = 5

    private static func readDatabaseVersion(at url: URL) -> Int {
        var handle: OpaquePointer?
        guard sqlite3_open_v2(url.path, &handle, SQLITE_OPEN_READWRITE, nil) == SQLITE_OK, let handle else {
            if let handle { sqlite3_close_v2(handle) }
            return 0
        }
        defer { sqlite3_close_v2(handle) }
        var stmt: OpaquePointer?
        defer { sqlite3_finalize(stmt) }
        guard sqlite3_prepare_v2(handle, "PRAGMA user_version", -1, &stmt, nil) == SQLITE_OK,
              sqlite3_step(stmt) == SQLITE_ROW else {
            return 0
        }
        return Int(sqlite3_column_int(stmt, 0))
    }

    private struct UserDataSnapshot {
        let favorites: [(id: Int64, mdc: String, translitRaw: String)]
        let stacks: [(title: String, mdc: String, direction: String, frameMode: String, createdAt: Double)]
        let flashStats: [(literalId: Int64, correctCount: Int32, wrongCount: Int32, lastPracticedAt: Double)]
        let flashActivityDays: [(dayKey: String, attempts: Int32, correctCount: Int32, xpEarned: Int32, goalTarget: Int32, goalMet: Int32)]
        let flashStreakMeta: (currentAnswerStreak: Int32, bestAnswerStreak: Int32, bestDayStreak: Int32, dailyGoal: Int32, totalXp: Int32)?

        static let empty = UserDataSnapshot(
            favorites: [],
            stacks: [],
            flashStats: [],
            flashActivityDays: [],
            flashStreakMeta: nil
        )
    }

    private static func readUserDataSnapshot(at url: URL) -> UserDataSnapshot {
        var handle: OpaquePointer?
        guard sqlite3_open_v2(url.path, &handle, SQLITE_OPEN_READWRITE, nil) == SQLITE_OK, let handle else {
            if let handle { sqlite3_close_v2(handle) }
            return .empty
        }
        defer { sqlite3_close_v2(handle) }

        var favorites: [(id: Int64, mdc: String, translitRaw: String)] = []
        var favStmt: OpaquePointer?
        if sqlite3_prepare_v2(handle, "SELECT id, mdc, translitRaw FROM entries WHERE isFavorite != 0", -1, &favStmt, nil) == SQLITE_OK {
            while sqlite3_step(favStmt) == SQLITE_ROW {
                let id = sqlite3_column_int64(favStmt, 0)
                let mdc = sqlite3_column_text(favStmt, 1).map { String(cString: $0) } ?? ""
                let tr = sqlite3_column_text(favStmt, 2).map { String(cString: $0) } ?? ""
                favorites.append((id, mdc, tr))
            }
        }
        sqlite3_finalize(favStmt)

        var stacks: [(title: String, mdc: String, direction: String, frameMode: String, createdAt: Double)] = []
        var stackStmt: OpaquePointer?
        if sqlite3_prepare_v2(handle, "SELECT title, mdc, direction, frameMode, createdAt FROM custom_stacks", -1, &stackStmt, nil) == SQLITE_OK {
            while sqlite3_step(stackStmt) == SQLITE_ROW {
                let title = sqlite3_column_text(stackStmt, 0).map { String(cString: $0) } ?? ""
                let mdc = sqlite3_column_text(stackStmt, 1).map { String(cString: $0) } ?? ""
                let dir = sqlite3_column_text(stackStmt, 2).map { String(cString: $0) } ?? ""
                let frame = sqlite3_column_text(stackStmt, 3).map { String(cString: $0) } ?? ""
                let ts = sqlite3_column_double(stackStmt, 4)
                stacks.append((title, mdc, dir, frame, ts))
            }
        }
        sqlite3_finalize(stackStmt)

        var flashStats: [(literalId: Int64, correctCount: Int32, wrongCount: Int32, lastPracticedAt: Double)] = []
        var flashStmt: OpaquePointer?
        if sqlite3_prepare_v2(handle, "SELECT literalId, correctCount, wrongCount, lastPracticedAt FROM flash_stats", -1, &flashStmt, nil) == SQLITE_OK {
            while sqlite3_step(flashStmt) == SQLITE_ROW {
                let lid = sqlite3_column_int64(flashStmt, 0)
                let c = sqlite3_column_int(flashStmt, 1)
                let w = sqlite3_column_int(flashStmt, 2)
                let ts = sqlite3_column_double(flashStmt, 3)
                flashStats.append((lid, c, w, ts))
            }
        }
        sqlite3_finalize(flashStmt)

        var flashActivityDays: [(dayKey: String, attempts: Int32, correctCount: Int32, xpEarned: Int32, goalTarget: Int32, goalMet: Int32)] = []
        var dayStmt: OpaquePointer?
        if sqlite3_prepare_v2(handle, "SELECT dayKey, attempts, correctCount, xpEarned, goalTarget, goalMet FROM flash_activity_days", -1, &dayStmt, nil) == SQLITE_OK {
            while sqlite3_step(dayStmt) == SQLITE_ROW {
                let dayKey = sqlite3_column_text(dayStmt, 0).map { String(cString: $0) } ?? ""
                let attempts = sqlite3_column_int(dayStmt, 1)
                let correct = sqlite3_column_int(dayStmt, 2)
                let xp = sqlite3_column_int(dayStmt, 3)
                let goalTarget = sqlite3_column_int(dayStmt, 4)
                let goalMet = sqlite3_column_int(dayStmt, 5)
                if !dayKey.isEmpty {
                    flashActivityDays.append((dayKey, attempts, correct, xp, goalTarget, goalMet))
                }
            }
        } else {
            sqlite3_finalize(dayStmt)
            dayStmt = nil
            if sqlite3_prepare_v2(handle, "SELECT dayKey, attempts, correctCount FROM flash_activity_days", -1, &dayStmt, nil) == SQLITE_OK {
                let defGoal = Int32(FlashStreakSummary.defaultDailyGoal)
                while sqlite3_step(dayStmt) == SQLITE_ROW {
                    let dayKey = sqlite3_column_text(dayStmt, 0).map { String(cString: $0) } ?? ""
                    let attempts = sqlite3_column_int(dayStmt, 1)
                    let correct = sqlite3_column_int(dayStmt, 2)
                    if !dayKey.isEmpty {
                        flashActivityDays.append((dayKey, attempts, correct, correct * 10, defGoal, attempts >= defGoal ? 1 : 0))
                    }
                }
            }
        }
        sqlite3_finalize(dayStmt)

        var flashStreakMeta: (currentAnswerStreak: Int32, bestAnswerStreak: Int32, bestDayStreak: Int32, dailyGoal: Int32, totalXp: Int32)? = nil
        var metaStmt: OpaquePointer?
        if sqlite3_prepare_v2(handle, "SELECT currentAnswerStreak, bestAnswerStreak, bestDayStreak, dailyGoal, totalXp FROM flash_streak_meta WHERE id = 1", -1, &metaStmt, nil) == SQLITE_OK {
            if sqlite3_step(metaStmt) == SQLITE_ROW {
                flashStreakMeta = (
                    sqlite3_column_int(metaStmt, 0),
                    sqlite3_column_int(metaStmt, 1),
                    sqlite3_column_int(metaStmt, 2),
                    max(1, sqlite3_column_int(metaStmt, 3)),
                    max(0, sqlite3_column_int(metaStmt, 4))
                )
            }
        } else {
            sqlite3_finalize(metaStmt)
            metaStmt = nil
            if sqlite3_prepare_v2(handle, "SELECT currentAnswerStreak, bestAnswerStreak, bestDayStreak FROM flash_streak_meta WHERE id = 1", -1, &metaStmt, nil) == SQLITE_OK {
                if sqlite3_step(metaStmt) == SQLITE_ROW {
                    flashStreakMeta = (
                        sqlite3_column_int(metaStmt, 0),
                        sqlite3_column_int(metaStmt, 1),
                        sqlite3_column_int(metaStmt, 2),
                        Int32(FlashStreakSummary.defaultDailyGoal),
                        0
                    )
                }
            }
        }
        sqlite3_finalize(metaStmt)

        return UserDataSnapshot(
            favorites: favorites,
            stacks: stacks,
            flashStats: flashStats,
            flashActivityDays: flashActivityDays,
            flashStreakMeta: flashStreakMeta
        )
    }

    /// Writes the user's favorites, saved stacks and flash statistics into the database at `url`.
    /// Runs in a single transaction and returns `false` (rolling back) if any statement fails,
    /// so the caller can keep the previous database instead of losing user data.
    private static func restoreUserDataSnapshot(at url: URL, snapshot: UserDataSnapshot) -> Bool {
        let favorites = snapshot.favorites
        let stacks = snapshot.stacks
        let flashStats = snapshot.flashStats
        let flashActivityDays = snapshot.flashActivityDays
        let flashStreakMeta = snapshot.flashStreakMeta
        guard !favorites.isEmpty || !stacks.isEmpty || !flashStats.isEmpty || !flashActivityDays.isEmpty || flashStreakMeta != nil else { return true }
        var handle: OpaquePointer?
        guard sqlite3_open_v2(url.path, &handle, SQLITE_OPEN_READWRITE, nil) == SQLITE_OK, let handle else {
            if let handle { sqlite3_close_v2(handle) }
            return false
        }
        defer { sqlite3_close_v2(handle) }

        let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

        func exec(_ sql: String) -> Bool {
            sqlite3_exec(handle, sql, nil, nil, nil) == SQLITE_OK
        }

        func run(_ sql: String, rows: Int, bind: (OpaquePointer, Int) -> Void) -> Bool {
            var stmt: OpaquePointer?
            guard sqlite3_prepare_v2(handle, sql, -1, &stmt, nil) == SQLITE_OK, let stmt else { return false }
            defer { sqlite3_finalize(stmt) }
            for row in 0..<rows {
                sqlite3_reset(stmt)
                sqlite3_clear_bindings(stmt)
                bind(stmt, row)
                guard sqlite3_step(stmt) == SQLITE_DONE else { return false }
            }
            return true
        }

        guard exec("BEGIN IMMEDIATE TRANSACTION") else { return false }

        // Prefer the original row id when it still holds the same word; otherwise fall back to
        // the first row with the same MdC + transliteration (never marks duplicates en masse).
        let favoriteSQL = """
        UPDATE entries SET isFavorite = 1 WHERE id = COALESCE(
            (SELECT id FROM entries WHERE id = ?1 AND mdc = ?2 AND translitRaw = ?3),
            (SELECT id FROM entries WHERE mdc = ?2 AND translitRaw = ?3 ORDER BY id LIMIT 1)
        )
        """
        let ok =
            run(favoriteSQL, rows: favorites.count) { stmt, i in
                sqlite3_bind_int64(stmt, 1, favorites[i].id)
                sqlite3_bind_text(stmt, 2, favorites[i].mdc, -1, transient)
                sqlite3_bind_text(stmt, 3, favorites[i].translitRaw, -1, transient)
            }
            && exec("""
            CREATE TABLE IF NOT EXISTS custom_stacks (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                title TEXT NOT NULL,
                mdc TEXT NOT NULL,
                direction TEXT NOT NULL,
                frameMode TEXT NOT NULL,
                createdAt REAL NOT NULL
            )
            """)
            && run("INSERT INTO custom_stacks (title, mdc, direction, frameMode, createdAt) VALUES (?, ?, ?, ?, ?)", rows: stacks.count) { stmt, i in
                sqlite3_bind_text(stmt, 1, stacks[i].title, -1, transient)
                sqlite3_bind_text(stmt, 2, stacks[i].mdc, -1, transient)
                sqlite3_bind_text(stmt, 3, stacks[i].direction, -1, transient)
                sqlite3_bind_text(stmt, 4, stacks[i].frameMode, -1, transient)
                sqlite3_bind_double(stmt, 5, stacks[i].createdAt)
            }
            && exec("""
            CREATE TABLE IF NOT EXISTS flash_stats (
                literalId INTEGER PRIMARY KEY,
                correctCount INTEGER NOT NULL DEFAULT 0,
                wrongCount INTEGER NOT NULL DEFAULT 0,
                lastPracticedAt REAL NOT NULL DEFAULT 0
            )
            """)
            && run("INSERT OR REPLACE INTO flash_stats (literalId, correctCount, wrongCount, lastPracticedAt) VALUES (?, ?, ?, ?)", rows: flashStats.count) { stmt, i in
                sqlite3_bind_int64(stmt, 1, flashStats[i].literalId)
                sqlite3_bind_int(stmt, 2, flashStats[i].correctCount)
                sqlite3_bind_int(stmt, 3, flashStats[i].wrongCount)
                sqlite3_bind_double(stmt, 4, flashStats[i].lastPracticedAt)
            }
            && exec("""
            CREATE TABLE IF NOT EXISTS flash_activity_days (
                dayKey TEXT PRIMARY KEY,
                attempts INTEGER NOT NULL DEFAULT 0,
                correctCount INTEGER NOT NULL DEFAULT 0,
                xpEarned INTEGER NOT NULL DEFAULT 0,
                goalTarget INTEGER NOT NULL DEFAULT 20,
                goalMet INTEGER NOT NULL DEFAULT 0
            )
            """)
            && run("INSERT OR REPLACE INTO flash_activity_days (dayKey, attempts, correctCount, xpEarned, goalTarget, goalMet) VALUES (?, ?, ?, ?, ?, ?)", rows: flashActivityDays.count) { stmt, i in
                sqlite3_bind_text(stmt, 1, flashActivityDays[i].dayKey, -1, transient)
                sqlite3_bind_int(stmt, 2, flashActivityDays[i].attempts)
                sqlite3_bind_int(stmt, 3, flashActivityDays[i].correctCount)
                sqlite3_bind_int(stmt, 4, flashActivityDays[i].xpEarned)
                sqlite3_bind_int(stmt, 5, flashActivityDays[i].goalTarget)
                sqlite3_bind_int(stmt, 6, flashActivityDays[i].goalMet)
            }
            && exec("""
            CREATE TABLE IF NOT EXISTS flash_streak_meta (
                id INTEGER PRIMARY KEY CHECK (id = 1),
                currentAnswerStreak INTEGER NOT NULL DEFAULT 0,
                bestAnswerStreak INTEGER NOT NULL DEFAULT 0,
                bestDayStreak INTEGER NOT NULL DEFAULT 0,
                dailyGoal INTEGER NOT NULL DEFAULT 20,
                totalXp INTEGER NOT NULL DEFAULT 0
            )
            """)
            && (flashStreakMeta == nil || run("INSERT OR REPLACE INTO flash_streak_meta (id, currentAnswerStreak, bestAnswerStreak, bestDayStreak, dailyGoal, totalXp) VALUES (1, ?, ?, ?, ?, ?)", rows: 1) { stmt, _ in
                if let meta = flashStreakMeta {
                    sqlite3_bind_int(stmt, 1, meta.currentAnswerStreak)
                    sqlite3_bind_int(stmt, 2, meta.bestAnswerStreak)
                    sqlite3_bind_int(stmt, 3, meta.bestDayStreak)
                    sqlite3_bind_int(stmt, 4, meta.dailyGoal)
                    sqlite3_bind_int(stmt, 5, meta.totalXp)
                }
            })

        guard ok, exec("COMMIT") else {
            _ = exec("ROLLBACK")
            return false
        }
        return true
    }

    /// Folds any pending WAL frames into the main database file so the -wal/-shm files can be
    /// removed without losing data (and so a stale WAL can never be replayed onto a new file).
    private static func checkpointAndCloseWAL(at url: URL) -> Bool {
        var handle: OpaquePointer?
        guard sqlite3_open_v2(url.path, &handle, SQLITE_OPEN_READWRITE, nil) == SQLITE_OK, let handle else {
            if let handle { sqlite3_close_v2(handle) }
            return false
        }
        defer { sqlite3_close_v2(handle) }
        return sqlite3_wal_checkpoint_v2(handle, nil, SQLITE_CHECKPOINT_TRUNCATE, nil, nil) == SQLITE_OK
    }

    private static func resolveWritableDatabaseURL() throws -> URL {
        let fm = FileManager.default
        let appSupport = try fm.url(
            for: .applicationSupportDirectory,
            in: .userDomainMask,
            appropriateFor: nil,
            create: true
        )
        let dir = appSupport.appendingPathComponent("HieroDict", isDirectory: true)
        if !fm.fileExists(atPath: dir.path) {
            try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        }
        let targetURL = dir.appendingPathComponent("hierodict.db")
        let validExisting = isValidDatabase(at: targetURL)
        let currentVersion = validExisting ? readDatabaseVersion(at: targetURL) : 0
        if !validExisting || currentVersion < bundledDbVersion {
            guard let bundledURL = ResourceLocator.url(forResource: "hierodict", withExtension: "db") else {
                if validExisting {
                    return targetURL
                }
                throw NSError(
                    domain: "HieroDict.SQLite",
                    code: 2,
                    userInfo: [NSLocalizedDescriptionKey: "Bundled hierodict.db resource was not found."]
                )
            }
            let walURL = dir.appendingPathComponent("hierodict.db-wal")
            let shmURL = dir.appendingPathComponent("hierodict.db-shm")

            guard validExisting else {
                // Nothing worth preserving: install the bundled copy directly.
                try? fm.removeItem(at: targetURL)
                try? fm.removeItem(at: walURL)
                try? fm.removeItem(at: shmURL)
                try fm.copyItem(at: bundledURL, to: targetURL)
                return targetURL
            }

            // Upgrade: build the new database next to the old one, carry the user's data over,
            // and only swap it in once everything succeeded. On any failure the old database
            // (and the user's favorites, stacks and flash statistics) stays untouched.
            let stagingURL = dir.appendingPathComponent("hierodict.db.upgrade")
            try? fm.removeItem(at: stagingURL)
            do {
                guard checkpointAndCloseWAL(at: targetURL) else {
                    throw NSError(domain: "HieroDict.SQLite", code: 3, userInfo: [NSLocalizedDescriptionKey: "Could not checkpoint the existing database."])
                }
                let snapshot = readUserDataSnapshot(at: targetURL)
                try fm.copyItem(at: bundledURL, to: stagingURL)
                guard restoreUserDataSnapshot(at: stagingURL, snapshot: snapshot) else {
                    throw NSError(domain: "HieroDict.SQLite", code: 4, userInfo: [NSLocalizedDescriptionKey: "Could not migrate user data into the new database."])
                }
                try? fm.removeItem(at: walURL)
                try? fm.removeItem(at: shmURL)
                _ = try fm.replaceItemAt(targetURL, withItemAt: stagingURL)
            } catch {
                try? fm.removeItem(at: stagingURL)
                NSLog("HieroDict: database upgrade skipped, keeping existing database: \(error.localizedDescription)")
            }
        }
        return targetURL
    }

    func fetchAllEntries() -> [HieroEntry] {
        queue.sync {
            queryEntries(sql: "SELECT id, mdc, glyph, translit, translitRaw, translation, meaning, pos, gardinerCodesCsv, isFavorite FROM entries ORDER BY id ASC", bindings: [])
        }
    }

    func fetchEntriesBySign(_ signCode: String) -> [HieroEntry] {
        queue.sync {
            let sql = """
            SELECT DISTINCT e.id, e.mdc, e.glyph, e.translit, e.translitRaw, e.translation, e.meaning, e.pos, e.gardinerCodesCsv, e.isFavorite
            FROM entries e
            INNER JOIN word_sign_cross_ref r ON e.id = r.wordId
            WHERE UPPER(r.signCode) = UPPER(?)
            ORDER BY e.id ASC
            LIMIT 400
            """
            return queryEntries(sql: sql, bindings: [signCode])
        }
    }

    private static func escapeLike(_ value: String) -> String {
        value
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "%", with: "\\%")
            .replacingOccurrences(of: "_", with: "\\_")
    }

    private static func escapeGlob(_ value: String) -> String {
        var escaped = ""
        for ch in value {
            switch ch {
            case "*": escaped += "[*]"
            case "?": escaped += "[?]"
            case "[": escaped += "[[]"
            default: escaped.append(ch)
            }
        }
        return escaped
    }

    func searchEntries(
        query: String,
        resolvedGlyphs: String = "",
        limit: Int? = nil
    ) -> [HieroEntry] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }
        let escapedLike = Self.escapeLike(trimmed)
        let escapedGlob = Self.escapeGlob(trimmed)
        let normalizedMdc = trimmed
            .replacingOccurrences(of: "^^", with: "-")
            .replacingOccurrences(of: ":", with: "-")
            .replacingOccurrences(of: "*", with: "-")
            .replacingOccurrences(of: "&", with: "-")
            .replacingOccurrences(of: " ", with: "-")
            .replacingOccurrences(of: "<", with: "")
            .replacingOccurrences(of: ">", with: "")
            .replacingOccurrences(of: "(", with: "")
            .replacingOccurrences(of: ")", with: "")
        let escapedNormMdc = Self.escapeLike(normalizedMdc)
        let cleanGlyphs = resolvedGlyphs.trimmingCharacters(in: .whitespacesAndNewlines)
        let escapedGlyphs = Self.escapeLike(cleanGlyphs)
        let hasGlyphs = !cleanGlyphs.isEmpty && cleanGlyphs != trimmed
        let limitClause = limit.map { " LIMIT \(max(1, $0))" } ?? ""

        let glyphFilter = hasGlyphs
            ? " OR e.glyph LIKE '%' || ? || '%' ESCAPE '\\'"
            : ""
        let glyphExactRank = hasGlyphs
            ? "WHEN e.glyph = ? THEN 0"
            : ""
        let glyphPrefixRank = hasGlyphs
            ? "WHEN e.glyph LIKE ? || '%' ESCAPE '\\' THEN 2"
            : ""
        let glyphContainsRank = hasGlyphs
            ? "WHEN e.glyph LIKE '%' || ? || '%' ESCAPE '\\' THEN 4"
            : ""

        let sql = """
        SELECT e.id, e.mdc, e.glyph, e.translit, e.translitRaw, e.translation, e.meaning, e.pos, e.gardinerCodesCsv, e.isFavorite
        FROM entries e
        WHERE e.mdc LIKE '%' || ? || '%' ESCAPE '\\'
           OR REPLACE(REPLACE(REPLACE(REPLACE(REPLACE(REPLACE(REPLACE(REPLACE(e.mdc, '^^', '-'), ':', '-'), '*', '-'), '&', '-'), '<', ''), '>', ''), '(', ''), ')', '') LIKE '%' || ? || '%' ESCAPE '\\'
           OR e.translit LIKE '%' || ? || '%' ESCAPE '\\'
           OR e.translitRaw LIKE '%' || ? || '%' ESCAPE '\\'
           OR e.glyph LIKE '%' || ? || '%' ESCAPE '\\'
           OR e.translation LIKE '%' || ? || '%' ESCAPE '\\'
           OR e.meaning LIKE '%' || ? || '%' ESCAPE '\\'
           OR EXISTS (
               SELECT 1 FROM word_sign_cross_ref r
               WHERE r.wordId = e.id
                 AND UPPER(r.signCode) LIKE '%' || UPPER(?) || '%' ESCAPE '\\'
           )\(glyphFilter)
        ORDER BY CASE
            WHEN e.mdc = ? OR e.translit = ? OR e.translitRaw = ? OR e.glyph = ? THEN 0
            \(glyphExactRank)
            WHEN LOWER(e.translation) = LOWER(?) OR LOWER(e.meaning) = LOWER(?)
              OR EXISTS (
                  SELECT 1 FROM word_sign_cross_ref r
                  WHERE r.wordId = e.id AND UPPER(r.signCode) = UPPER(?)
              ) THEN 1
            WHEN e.mdc GLOB ? || '*' OR e.translit GLOB ? || '*' OR e.translitRaw GLOB ? || '*'
              OR e.glyph LIKE ? || '%' ESCAPE '\\'
              OR e.translation LIKE ? || '%' ESCAPE '\\' THEN 2
            \(glyphPrefixRank)
            WHEN e.mdc LIKE ? || '%' ESCAPE '\\'
              OR e.translit LIKE ? || '%' ESCAPE '\\'
              OR e.translitRaw LIKE ? || '%' ESCAPE '\\' THEN 3
            WHEN e.mdc LIKE '%' || ? || '%' ESCAPE '\\'
              OR INSTR(e.translit, ?) > 0
              OR INSTR(e.translitRaw, ?) > 0
              OR e.glyph LIKE '%' || ? || '%' ESCAPE '\\'
              OR e.translation LIKE '%' || ? || '%' ESCAPE '\\' THEN 4
            \(glyphContainsRank)
            ELSE 5
        END, e.id ASC\(limitClause)
        """

        var bindings: [String] = [
            escapedLike, escapedNormMdc, escapedLike, escapedLike,
            escapedLike, escapedLike, escapedLike, escapedLike
        ]
        if hasGlyphs {
            bindings.append(escapedGlyphs)
        }
        bindings.append(contentsOf: [trimmed, trimmed, trimmed, trimmed])
        if hasGlyphs {
            bindings.append(cleanGlyphs)
        }
        bindings.append(contentsOf: [trimmed, trimmed, trimmed])
        bindings.append(contentsOf: [escapedGlob, escapedGlob, escapedGlob, escapedLike, escapedLike])
        if hasGlyphs {
            bindings.append(escapedGlyphs)
        }
        bindings.append(contentsOf: [escapedLike, escapedLike, escapedLike])
        bindings.append(contentsOf: [escapedLike, trimmed, trimmed, escapedLike, escapedLike])
        if hasGlyphs {
            bindings.append(escapedGlyphs)
        }

        return queue.sync {
            queryEntries(sql: sql, bindings: bindings)
        }
    }

    func searchSigns(query: String, limit: Int = 24) -> [GardinerSign] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }
        let escapedLike = Self.escapeLike(trimmed)

        return queue.sync {
            guard let db else { return [] }
            let sql = """
            SELECT code, categoryCode, glyph, name, meaning, num
            FROM gardiner_signs
            WHERE UPPER(code) LIKE '%' || UPPER(?) || '%' ESCAPE '\\'
               OR glyph LIKE '%' || ? || '%' ESCAPE '\\'
               OR name LIKE '%' || ? || '%' ESCAPE '\\'
               OR meaning LIKE '%' || ? || '%' ESCAPE '\\'
            ORDER BY CASE
                WHEN UPPER(code) = UPPER(?) OR glyph = ? THEN 0
                WHEN UPPER(code) LIKE UPPER(?) || '%' ESCAPE '\\' OR glyph LIKE ? || '%' ESCAPE '\\' THEN 1
                WHEN LOWER(name) LIKE LOWER(?) || '%' ESCAPE '\\' OR LOWER(meaning) LIKE LOWER(?) || '%' ESCAPE '\\' THEN 2
                ELSE 3
            END, num ASC, code ASC
            LIMIT ?
            """
            var stmt: OpaquePointer?
            defer { sqlite3_finalize(stmt) }
            guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return [] }

            let textBindings = [
                escapedLike, escapedLike, escapedLike, escapedLike,
                trimmed, trimmed,
                escapedLike, escapedLike,
                escapedLike, escapedLike
            ]
            for (index, value) in textBindings.enumerated() {
                sqlite3_bind_text(stmt, Int32(index + 1), value, -1, transientDestructor)
            }
            sqlite3_bind_int(stmt, Int32(textBindings.count + 1), Int32(max(1, limit)))

            var signs: [GardinerSign] = []
            while sqlite3_step(stmt) == SQLITE_ROW {
                signs.append(
                    GardinerSign(
                        code: columnString(stmt, 0),
                        categoryCode: columnString(stmt, 1),
                        glyph: columnString(stmt, 2),
                        name: columnString(stmt, 3),
                        meaning: columnString(stmt, 4),
                        num: Int(sqlite3_column_int(stmt, 5))
                    )
                )
            }
            return signs
        }
    }

    func fetchAllCategoriesWithSigns() -> [GardinerCategory] {
        queue.sync {
            guard let db else { return [] }

            var signsByCategory: [String: [GardinerSign]] = [:]
            let signSQL = "SELECT code, categoryCode, glyph, name, meaning, num FROM gardiner_signs ORDER BY num ASC, code ASC"
            var signStmt: OpaquePointer?
            if sqlite3_prepare_v2(db, signSQL, -1, &signStmt, nil) == SQLITE_OK {
                while sqlite3_step(signStmt) == SQLITE_ROW {
                    let code = columnString(signStmt, 0)
                    let catCode = columnString(signStmt, 1)
                    let glyph = columnString(signStmt, 2)
                    let name = columnString(signStmt, 3)
                    let meaning = columnString(signStmt, 4)
                    let num = Int(sqlite3_column_int(signStmt, 5))
                    let sign = GardinerSign(
                        code: code,
                        categoryCode: catCode,
                        glyph: glyph,
                        name: name,
                        meaning: meaning,
                        num: num
                    )
                    signsByCategory[catCode, default: []].append(sign)
                }
            }
            sqlite3_finalize(signStmt)

            var categories: [GardinerCategory] = []
            let catSQL = "SELECT code, title, description, count, sortOrder FROM gardiner_categories ORDER BY sortOrder ASC"
            var catStmt: OpaquePointer?
            if sqlite3_prepare_v2(db, catSQL, -1, &catStmt, nil) == SQLITE_OK {
                while sqlite3_step(catStmt) == SQLITE_ROW {
                    let code = columnString(catStmt, 0)
                    let title = columnString(catStmt, 1)
                    let description = columnString(catStmt, 2)
                    let count = Int(sqlite3_column_int(catStmt, 3))
                    let sortOrder = Int(sqlite3_column_int(catStmt, 4))
                    let signs = signsByCategory[code] ?? []
                    categories.append(
                        GardinerCategory(
                            code: code,
                            title: title,
                            description: description,
                            count: count,
                            sortOrder: sortOrder,
                            signs: signs
                        )
                    )
                }
            }
            sqlite3_finalize(catStmt)
            return categories
        }
    }

    func fetchSignDetails(code: String) -> GardinerSign? {
        queue.sync {
            guard let db else { return nil }
            let sql = "SELECT code, categoryCode, glyph, name, meaning, num FROM gardiner_signs WHERE UPPER(code) = UPPER(?) LIMIT 1"
            var stmt: OpaquePointer?
            defer { sqlite3_finalize(stmt) }
            guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return nil }
            sqlite3_bind_text(stmt, 1, code, -1, transientDestructor)
            guard sqlite3_step(stmt) == SQLITE_ROW else { return nil }
            return GardinerSign(
                code: columnString(stmt, 0),
                categoryCode: columnString(stmt, 1),
                glyph: columnString(stmt, 2),
                name: columnString(stmt, 3),
                meaning: columnString(stmt, 4),
                num: Int(sqlite3_column_int(stmt, 5))
            )
        }
    }

    func toggleFavorite(id: Int) {
        queue.sync {
            guard let db else { return }
            let sql = "UPDATE entries SET isFavorite = NOT isFavorite WHERE id = ?"
            var stmt: OpaquePointer?
            defer { sqlite3_finalize(stmt) }
            if sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK {
                sqlite3_bind_int64(stmt, 1, sqlite3_int64(id))
                sqlite3_step(stmt)
            }
        }
    }

    func clearAllFavorites() {
        queue.sync {
            guard let db else { return }
            let sql = "UPDATE entries SET isFavorite = 0"
            var stmt: OpaquePointer?
            defer { sqlite3_finalize(stmt) }
            if sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK {
                sqlite3_step(stmt)
            }
        }
    }

    func fetchSavedStacks() -> [SavedStack] {
        queue.sync {
            guard let db else { return [] }
            let sql = "SELECT id, title, mdc, direction, frameMode, createdAt FROM custom_stacks ORDER BY createdAt DESC, id DESC"
            var stmt: OpaquePointer?
            defer { sqlite3_finalize(stmt) }
            guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return [] }

            var items: [SavedStack] = []
            while sqlite3_step(stmt) == SQLITE_ROW {
                let id = Int(sqlite3_column_int64(stmt, 0))
                let title = columnString(stmt, 1)
                let mdc = columnString(stmt, 2)
                let dirRaw = columnString(stmt, 3)
                let frameRaw = columnString(stmt, 4)
                let ts = sqlite3_column_double(stmt, 5)
                items.append(
                    SavedStack(
                        id: id,
                        title: title,
                        mdc: mdc,
                        direction: ReadingDirection(rawValue: dirRaw) ?? .ltr,
                        frame: EnclosureFrame(rawValue: frameRaw) ?? .none,
                        createdAt: Date(timeIntervalSince1970: ts)
                    )
                )
            }
            return items
        }
    }

    func saveStack(title: String, mdc: String, direction: ReadingDirection, frame: EnclosureFrame) {
        queue.sync {
            guard let db else { return }
            let sql = "INSERT INTO custom_stacks (title, mdc, direction, frameMode, createdAt) VALUES (?, ?, ?, ?, ?)"
            var stmt: OpaquePointer?
            defer { sqlite3_finalize(stmt) }
            if sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK {
                sqlite3_bind_text(stmt, 1, title, -1, transientDestructor)
                sqlite3_bind_text(stmt, 2, mdc, -1, transientDestructor)
                sqlite3_bind_text(stmt, 3, direction.rawValue, -1, transientDestructor)
                sqlite3_bind_text(stmt, 4, frame.rawValue, -1, transientDestructor)
                sqlite3_bind_double(stmt, 5, Date().timeIntervalSince1970)
                sqlite3_step(stmt)
            }
        }
    }

    func deleteStack(id: Int) {
        queue.sync {
            guard let db else { return }
            let sql = "DELETE FROM custom_stacks WHERE id = ?"
            var stmt: OpaquePointer?
            defer { sqlite3_finalize(stmt) }
            if sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK {
                sqlite3_bind_int64(stmt, 1, sqlite3_int64(id))
                sqlite3_step(stmt)
            }
        }
    }

    func fetchPharaohKingdoms() -> [PharaohKingdom] {
        queue.sync {
            guard let db else { return [] }
            let sql = "SELECT id, name, dateStart, dateEnd, sortOrder FROM pharaoh_kingdoms ORDER BY sortOrder ASC"
            var stmt: OpaquePointer?
            defer { sqlite3_finalize(stmt) }
            guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return [] }
            var results: [PharaohKingdom] = []
            while sqlite3_step(stmt) == SQLITE_ROW {
                results.append(
                    PharaohKingdom(
                        id: Int(sqlite3_column_int(stmt, 0)),
                        name: columnString(stmt, 1),
                        dateStart: Int(sqlite3_column_int(stmt, 2)),
                        dateEnd: Int(sqlite3_column_int(stmt, 3)),
                        sortOrder: Int(sqlite3_column_int(stmt, 4))
                    )
                )
            }
            return results
        }
    }

    func fetchPharaohDynasties() -> [PharaohDynasty] {
        queue.sync {
            guard let db else { return [] }
            let sql = "SELECT id, kingdomId, name, dateStart, dateEnd, sortOrder FROM pharaoh_dynasties ORDER BY sortOrder ASC"
            var stmt: OpaquePointer?
            defer { sqlite3_finalize(stmt) }
            guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return [] }
            var results: [PharaohDynasty] = []
            while sqlite3_step(stmt) == SQLITE_ROW {
                results.append(
                    PharaohDynasty(
                        id: columnString(stmt, 0),
                        kingdomId: Int(sqlite3_column_int(stmt, 1)),
                        name: columnString(stmt, 2),
                        dateStart: Int(sqlite3_column_int(stmt, 3)),
                        dateEnd: Int(sqlite3_column_int(stmt, 4)),
                        sortOrder: Int(sqlite3_column_int(stmt, 5))
                    )
                )
            }
            return results
        }
    }

    func fetchAllPharaohsWithCartouches() -> [Pharaoh] {
        queue.sync {
            guard let db else { return [] }
            var cartouchesByPharaoh: [String: [PharaohCartouche]] = [:]
            let cSQL = "SELECT id, pharaohId, nameType, transliteration, mdcRaw, mdcNormalized, isVariant, signCodesCsv FROM pharaoh_cartouches ORDER BY id ASC"
            var cStmt: OpaquePointer?
            if sqlite3_prepare_v2(db, cSQL, -1, &cStmt, nil) == SQLITE_OK {
                while sqlite3_step(cStmt) == SQLITE_ROW {
                    let cid = Int(sqlite3_column_int64(cStmt, 0))
                    let pid = columnString(cStmt, 1)
                    let typeRaw = columnString(cStmt, 2)
                    let type = PharaohTitularyType(rawValue: typeRaw) ?? .prenomen
                    let translit = columnString(cStmt, 3)
                    let mdcRaw = columnString(cStmt, 4)
                    let mdcNorm = columnString(cStmt, 5)
                    let isVar = sqlite3_column_int(cStmt, 6) != 0
                    let csv = columnString(cStmt, 7)
                    let codes = csv
                        .split(separator: ",")
                        .map { String($0).trimmingCharacters(in: .whitespaces) }
                        .filter { !$0.isEmpty }
                    let cartouche = PharaohCartouche(
                        id: cid,
                        pharaohId: pid,
                        nameType: type,
                        transliteration: translit,
                        mdcRaw: mdcRaw,
                        mdcNormalized: mdcNorm,
                        isVariant: isVar,
                        signCodes: codes
                    )
                    cartouchesByPharaoh[pid, default: []].append(cartouche)
                }
            }
            sqlite3_finalize(cStmt)

            let pSQL = "SELECT id, kingdomId, dynastyId, name, altNames, horusTranslit, nebtiTranslit, goldenHorusTranslit, prenomenTranslit, nomenTranslit, sortOrder FROM pharaohs ORDER BY sortOrder ASC"
            var pStmt: OpaquePointer?
            defer { sqlite3_finalize(pStmt) }
            guard sqlite3_prepare_v2(db, pSQL, -1, &pStmt, nil) == SQLITE_OK else { return [] }
            var results: [Pharaoh] = []
            while sqlite3_step(pStmt) == SQLITE_ROW {
                let pid = columnString(pStmt, 0)
                results.append(
                    Pharaoh(
                        id: pid,
                        kingdomId: Int(sqlite3_column_int(pStmt, 1)),
                        dynastyId: columnString(pStmt, 2),
                        name: columnString(pStmt, 3),
                        altNames: columnString(pStmt, 4),
                        horusTranslit: columnString(pStmt, 5),
                        nebtiTranslit: columnString(pStmt, 6),
                        goldenHorusTranslit: columnString(pStmt, 7),
                        prenomenTranslit: columnString(pStmt, 8),
                        nomenTranslit: columnString(pStmt, 9),
                        sortOrder: Int(sqlite3_column_int(pStmt, 10)),
                        cartouches: cartouchesByPharaoh[pid] ?? []
                    )
                )
            }
            return results
        }
    }

    func fetchCartoucheSignCounts() -> [(code: String, count: Int)] {
        queue.sync {
            guard let db else { return [] }
            let sql = "SELECT signCode, COUNT(*) AS cnt FROM cartouche_sign_ref GROUP BY signCode ORDER BY cnt DESC, signCode ASC"
            var stmt: OpaquePointer?
            defer { sqlite3_finalize(stmt) }
            guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return [] }
            var results: [(code: String, count: Int)] = []
            while sqlite3_step(stmt) == SQLITE_ROW {
                let code = columnString(stmt, 0)
                let cnt = Int(sqlite3_column_int(stmt, 1))
                results.append((code: code, count: cnt))
            }
            return results
        }
    }

    func fetchFlashLiterals() -> [FlashLiteral] {
        queue.sync {
            guard let db else { return [] }
            let sql = """
            SELECT l.id, l.category, l.gardinerCode, l.glyph, l.translitRaw, l.translit, l.description,
                   l.inBeginner, l.inIntermediate, l.inAdvanced, l.sortOrder,
                   COALESCE(s.correctCount, 0), COALESCE(s.wrongCount, 0), COALESCE(s.lastPracticedAt, 0)
            FROM flash_literals l
            LEFT JOIN flash_stats s ON l.id = s.literalId
            ORDER BY l.sortOrder ASC, l.id ASC
            """
            var stmt: OpaquePointer?
            defer { sqlite3_finalize(stmt) }
            guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return [] }
            var results: [FlashLiteral] = []
            while sqlite3_step(stmt) == SQLITE_ROW {
                let id = Int(sqlite3_column_int(stmt, 0))
                let catRaw = columnString(stmt, 1)
                let category = LiteralCategory(rawValue: catRaw) ?? .uniliteral
                results.append(
                    FlashLiteral(
                        id: id,
                        category: category,
                        gardinerCode: columnString(stmt, 2),
                        glyph: columnString(stmt, 3),
                        translitRaw: columnString(stmt, 4),
                        translit: columnString(stmt, 5),
                        description: columnString(stmt, 6),
                        inBeginner: sqlite3_column_int(stmt, 7) != 0,
                        inIntermediate: sqlite3_column_int(stmt, 8) != 0,
                        inAdvanced: sqlite3_column_int(stmt, 9) != 0,
                        sortOrder: Int(sqlite3_column_int(stmt, 10)),
                        correctCount: Int(sqlite3_column_int(stmt, 11)),
                        wrongCount: Int(sqlite3_column_int(stmt, 12)),
                        lastPracticedAt: sqlite3_column_double(stmt, 13)
                    )
                )
            }
            return results
        }
    }

    private struct FlashMetaRow {
        let currentAnswerStreak: Int
        let bestAnswerStreak: Int
        let bestDayStreak: Int
        let dailyGoal: Int
        let totalXp: Int
    }

    private struct FlashDayRow {
        let attempts: Int
        let correctCount: Int
        let xpEarned: Int
        let goalTarget: Int
        let goalMet: Bool
    }

    func recordFlashAttempt(literalId: Int, isCorrect: Bool, timestamp: Double) -> FlashAttemptOutcome {
        queue.sync {
            guard let db else { return .empty }
            let sql = """
            INSERT INTO flash_stats (literalId, correctCount, wrongCount, lastPracticedAt)
            VALUES (?, ?, ?, ?)
            ON CONFLICT(literalId) DO UPDATE SET
                correctCount = correctCount + ?,
                wrongCount = wrongCount + ?,
                lastPracticedAt = ?
            """
            var stmt: OpaquePointer?
            let cInc: Int32 = isCorrect ? 1 : 0
            let wInc: Int32 = isCorrect ? 0 : 1
            if sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK {
                sqlite3_bind_int64(stmt, 1, sqlite3_int64(literalId))
                sqlite3_bind_int(stmt, 2, cInc)
                sqlite3_bind_int(stmt, 3, wInc)
                sqlite3_bind_double(stmt, 4, timestamp)
                sqlite3_bind_int(stmt, 5, cInc)
                sqlite3_bind_int(stmt, 6, wInc)
                sqlite3_bind_double(stmt, 7, timestamp)
                sqlite3_step(stmt)
            }
            sqlite3_finalize(stmt)

            let currentMeta = readFlashStreakMetaLocked(db: db)
            let dailyGoal = max(1, currentMeta.dailyGoal)

            let eventDate = Date(timeIntervalSince1970: timestamp)
            let calendar = Calendar.current
            let todayStart = calendar.startOfDay(for: eventDate)
            let dayKey = Self.dayKey(for: todayStart, calendar: calendar)
            let existingToday = readDayActivityLocked(db: db, dayKey: dayKey, fallbackGoal: dailyGoal)

            let yesterdayKey: String? = calendar.date(byAdding: .day, value: -1, to: todayStart)
                .map { Self.dayKey(for: $0, calendar: calendar) }
            let yesterdayRow = yesterdayKey.map { readDayActivityLocked(db: db, dayKey: $0, fallbackGoal: dailyGoal) }
            let hasContinuousActivity = existingToday.attempts > 0 || (yesterdayRow?.attempts ?? 0) > 0
            let effectiveAnswerStreak = hasContinuousActivity ? currentMeta.currentAnswerStreak : 0

            let nextAnswer = isCorrect ? (effectiveAnswerStreak + 1) : 0
            let nextBestAnswer = max(currentMeta.bestAnswerStreak, nextAnswer)

            let baseXp = isCorrect ? 10 : 0
            let comboBonusXp: Int = {
                guard isCorrect else { return 0 }
                if nextAnswer >= 10 { return 15 }
                if nextAnswer >= 5 { return 10 }
                if nextAnswer >= 3 { return 5 }
                return 0
            }()

            let newAttempts = existingToday.attempts + 1
            let newCorrect = existingToday.correctCount + (isCorrect ? 1 : 0)
            let wasGoalMet = existingToday.attempts >= dailyGoal
            let nowGoalMet = newAttempts >= dailyGoal
            let justCompletedDailyGoal = !wasGoalMet && nowGoalMet
            let dailyGoalBonusXp = justCompletedDailyGoal ? 25 : 0
            let xpGained = baseXp + comboBonusXp + dailyGoalBonusXp
            let newDayXp = existingToday.xpEarned + xpGained

            let daySQL = """
            INSERT OR REPLACE INTO flash_activity_days (dayKey, attempts, correctCount, xpEarned, goalTarget, goalMet)
            VALUES (?, ?, ?, ?, ?, ?)
            """
            var dayStmt: OpaquePointer?
            if sqlite3_prepare_v2(db, daySQL, -1, &dayStmt, nil) == SQLITE_OK {
                sqlite3_bind_text(dayStmt, 1, dayKey, -1, transientDestructor)
                sqlite3_bind_int(dayStmt, 2, Int32(newAttempts))
                sqlite3_bind_int(dayStmt, 3, Int32(newCorrect))
                sqlite3_bind_int(dayStmt, 4, Int32(newDayXp))
                sqlite3_bind_int(dayStmt, 5, Int32(dailyGoal))
                sqlite3_bind_int(dayStmt, 6, nowGoalMet ? 1 : 0)
                sqlite3_step(dayStmt)
            }
            sqlite3_finalize(dayStmt)

            let nextTotalXp = currentMeta.totalXp + xpGained
            let provisional = computeStreakSummaryLocked(
                db: db,
                now: eventDate,
                metaOverride: FlashMetaRow(
                    currentAnswerStreak: nextAnswer,
                    bestAnswerStreak: nextBestAnswer,
                    bestDayStreak: currentMeta.bestDayStreak,
                    dailyGoal: dailyGoal,
                    totalXp: nextTotalXp
                )
            )
            let nextBestDay = max(currentMeta.bestDayStreak, provisional.bestDayStreak)
            saveFlashStreakMetaLocked(
                db: db,
                meta: FlashMetaRow(
                    currentAnswerStreak: nextAnswer,
                    bestAnswerStreak: nextBestAnswer,
                    bestDayStreak: nextBestDay,
                    dailyGoal: dailyGoal,
                    totalXp: nextTotalXp
                )
            )

            let summary = FlashStreakSummary(
                currentDayStreak: provisional.currentDayStreak,
                bestDayStreak: nextBestDay,
                dailyGoal: dailyGoal,
                goalCompletedToday: provisional.goalCompletedToday,
                practicedToday: provisional.practicedToday,
                todayAttempts: provisional.todayAttempts,
                todayCorrect: provisional.todayCorrect,
                todayXp: provisional.todayXp,
                totalXp: nextTotalXp,
                currentAnswerStreak: nextAnswer,
                bestAnswerStreak: nextBestAnswer,
                totalGoalDays: provisional.totalGoalDays,
                totalActiveDays: provisional.totalActiveDays,
                lastBrokenStreak: provisional.lastBrokenStreak,
                recentDays: provisional.recentDays
            )
            return FlashAttemptOutcome(
                summary: summary,
                xpGained: xpGained,
                comboBonusXp: comboBonusXp,
                dailyGoalBonusXp: dailyGoalBonusXp,
                justCompletedDailyGoal: justCompletedDailyGoal
            )
        }
    }

    func setDailyFlashGoal(_ goal: Int, now: Date = Date()) -> FlashStreakSummary {
        queue.sync {
            guard let db else { return .empty }
            let sanitized = max(1, goal)
            let currentMeta = readFlashStreakMetaLocked(db: db)
            let todayKey = Self.dayKey(for: now)
            let todayRow = readDayActivityLocked(db: db, dayKey: todayKey, fallbackGoal: sanitized)

            if todayRow.attempts > 0 {
                let nowGoalMet = todayRow.attempts >= sanitized
                let updateSQL = """
                UPDATE flash_activity_days
                SET goalTarget = ?, goalMet = ?
                WHERE dayKey = ?
                """
                var stmt: OpaquePointer?
                if sqlite3_prepare_v2(db, updateSQL, -1, &stmt, nil) == SQLITE_OK {
                    sqlite3_bind_int(stmt, 1, Int32(sanitized))
                    sqlite3_bind_int(stmt, 2, nowGoalMet ? 1 : 0)
                    sqlite3_bind_text(stmt, 3, todayKey, -1, transientDestructor)
                    sqlite3_step(stmt)
                }
                sqlite3_finalize(stmt)
            }

            let updatedMeta = FlashMetaRow(
                currentAnswerStreak: currentMeta.currentAnswerStreak,
                bestAnswerStreak: currentMeta.bestAnswerStreak,
                bestDayStreak: currentMeta.bestDayStreak,
                dailyGoal: sanitized,
                totalXp: currentMeta.totalXp
            )
            let provisional = computeStreakSummaryLocked(db: db, now: now, metaOverride: updatedMeta)
            let finalBestDay = max(currentMeta.bestDayStreak, provisional.bestDayStreak)
            saveFlashStreakMetaLocked(
                db: db,
                meta: FlashMetaRow(
                    currentAnswerStreak: updatedMeta.currentAnswerStreak,
                    bestAnswerStreak: updatedMeta.bestAnswerStreak,
                    bestDayStreak: finalBestDay,
                    dailyGoal: sanitized,
                    totalXp: currentMeta.totalXp
                )
            )
            return computeStreakSummaryLocked(db: db, now: now, metaOverride: nil)
        }
    }

    func fetchFlashStreakSummary(now: Date = Date()) -> FlashStreakSummary {
        queue.sync {
            guard let db else { return .empty }
            return computeStreakSummaryLocked(db: db, now: now, metaOverride: nil)
        }
    }

    func fetchFlashMonthCalendar(year: Int, month: Int, now: Date = Date()) -> FlashMonthCalendar {
        queue.sync {
            guard let db else { return .empty }
            let meta = readFlashStreakMetaLocked(db: db)
            let dailyGoal = max(1, meta.dailyGoal)
            let daysMap = readAllDayActivitiesLocked(db: db, fallbackGoal: dailyGoal)

            var calendar = Calendar.current
            calendar.firstWeekday = 2

            let todayStart = calendar.startOfDay(for: now)
            let todayKey = Self.dayKey(for: todayStart, calendar: calendar)
            let todayComps = calendar.dateComponents([.year, .month], from: todayStart)
            let curYear = todayComps.year ?? year
            let curMonth = todayComps.month ?? month

            var monthComps = DateComponents()
            monthComps.year = year
            monthComps.month = month
            monthComps.day = 1
            guard let firstOfMonth = calendar.date(from: monthComps),
                  let dayRange = calendar.range(of: .day, in: .month, for: firstOfMonth) else {
                return .empty
            }

            let formatter = DateFormatter()
            formatter.calendar = calendar
            formatter.locale = Locale.current
            formatter.dateFormat = "LLLL yyyy"
            let title = formatter.string(from: firstOfMonth).capitalized

            let firstWeekdayNum = calendar.component(.weekday, from: firstOfMonth)
            let leadingEmpty = (firstWeekdayNum + 5) % 7
            let totalDays = dayRange.count
            let totalCells = ((leadingEmpty + totalDays + 6) / 7) * 7

            var cells: [FlashCalendarDay] = []
            cells.reserveCapacity(totalCells)

            var goalMetDays = 0
            var practicedDays = 0
            var totalAttempts = 0
            var totalXp = 0

            for index in 0..<totalCells {
                let dayOffset = index - leadingEmpty
                if dayOffset < 0 || dayOffset >= totalDays {
                    cells.append(
                        FlashCalendarDay(
                            id: "pad-\(year)-\(month)-\(index)",
                            dayKey: "",
                            dayNumber: 0,
                            isInMonth: false,
                            isToday: false,
                            isFuture: false,
                            attempts: 0,
                            correctCount: 0,
                            xpEarned: 0,
                            goalTarget: dailyGoal,
                            goalMet: false
                        )
                    )
                    continue
                }

                let dayNum = dayOffset + 1
                var dc = DateComponents()
                dc.year = year
                dc.month = month
                dc.day = dayNum
                let cellDate = calendar.date(from: dc) ?? firstOfMonth
                let key = Self.dayKey(for: cellDate, calendar: calendar)
                let isToday = (key == todayKey)
                let isFuture = cellDate > todayStart
                let row = daysMap[key]
                let attempts = row?.attempts ?? 0
                let correct = row?.correctCount ?? 0
                let xp = row?.xpEarned ?? 0
                let target = isToday ? dailyGoal : (row?.goalTarget ?? dailyGoal)
                let met = isToday
                    ? (attempts >= dailyGoal)
                    : ((row?.goalMet ?? false) || (attempts > 0 && attempts >= target))

                if met { goalMetDays += 1 }
                if attempts > 0 { practicedDays += 1 }
                totalAttempts += attempts
                totalXp += xp

                cells.append(
                    FlashCalendarDay(
                        id: key,
                        dayKey: key,
                        dayNumber: dayNum,
                        isInMonth: true,
                        isToday: isToday,
                        isFuture: isFuture,
                        attempts: attempts,
                        correctCount: correct,
                        xpEarned: xp,
                        goalTarget: target,
                        goalMet: met
                    )
                )
            }

            let canForward = (year < curYear) || (year == curYear && month < curMonth)
            return FlashMonthCalendar(
                year: year,
                month: month,
                title: title,
                days: cells,
                goalMetDays: goalMetDays,
                practicedDays: practicedDays,
                totalAttempts: totalAttempts,
                totalXp: totalXp,
                canNavigateForward: canForward
            )
        }
    }

    func fetchFlashProgressSeries(now: Date = Date()) -> [FlashProgressPoint] {
        queue.sync {
            guard let db else { return [] }
            let meta = readFlashStreakMetaLocked(db: db)
            let dailyGoal = max(1, meta.dailyGoal)
            let daysMap = readAllDayActivitiesLocked(db: db, fallbackGoal: dailyGoal)
            guard !daysMap.isEmpty else { return [] }

            let calendar = Calendar.current
            let todayStart = calendar.startOfDay(for: now)
            let todayKey = Self.dayKey(for: todayStart, calendar: calendar)

            var parsedDays: [(date: Date, key: String, row: FlashDayRow)] = []
            parsedDays.reserveCapacity(daysMap.count)
            for (key, row) in daysMap {
                if let parsed = Self.date(fromDayKey: key, calendar: calendar) {
                    let dayStart = calendar.startOfDay(for: parsed)
                    if dayStart <= todayStart {
                        parsedDays.append((dayStart, key, row))
                    }
                }
            }
            guard let earliestDate = parsedDays.map(\.date).min() else { return [] }

            let maxHistoryStart = calendar.date(byAdding: .day, value: -1095, to: todayStart) ?? earliestDate
            let startDate = max(earliestDate, maxHistoryStart)

            let totalRecordedXp = daysMap.values.reduce(0) { $0 + $1.xpEarned }
            var runningXp = max(0, meta.totalXp - totalRecordedXp)
            for item in parsedDays where item.date < startDate {
                runningXp += item.row.xpEarned
            }

            var points: [FlashProgressPoint] = []
            var cursor = startDate
            while cursor <= todayStart {
                let key = Self.dayKey(for: cursor, calendar: calendar)
                let isToday = (key == todayKey)
                let row = daysMap[key]
                let attempts = row?.attempts ?? 0
                let correct = row?.correctCount ?? 0
                let xp = row?.xpEarned ?? 0
                let target = isToday ? dailyGoal : (row?.goalTarget ?? dailyGoal)
                let met = isToday
                    ? (attempts >= dailyGoal)
                    : ((row?.goalMet ?? false) || (attempts > 0 && attempts >= target))

                runningXp += xp
                points.append(
                    FlashProgressPoint(
                        date: cursor,
                        dayKey: key,
                        attempts: attempts,
                        correctCount: correct,
                        xpEarned: xp,
                        cumulativeXp: runningXp,
                        goalTarget: target,
                        goalMet: met
                    )
                )

                guard let nextDay = calendar.date(byAdding: .day, value: 1, to: cursor), nextDay > cursor else {
                    break
                }
                cursor = nextDay
            }

            return points
        }
    }

    func resetFlashStats(category: LiteralCategory?) -> FlashStreakSummary {
        queue.sync {
            guard let db else { return .empty }
            if let category {
                let sql = "DELETE FROM flash_stats WHERE literalId IN (SELECT id FROM flash_literals WHERE category = ?)"
                var stmt: OpaquePointer?
                defer { sqlite3_finalize(stmt) }
                if sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK {
                    sqlite3_bind_text(stmt, 1, category.rawValue, -1, transientDestructor)
                    sqlite3_step(stmt)
                }
            } else {
                let currentGoal = max(1, readFlashStreakMetaLocked(db: db).dailyGoal)
                sqlite3_exec(db, "DELETE FROM flash_stats", nil, nil, nil)
                sqlite3_exec(db, "DELETE FROM flash_activity_days", nil, nil, nil)
                saveFlashStreakMetaLocked(
                    db: db,
                    meta: FlashMetaRow(
                        currentAnswerStreak: 0,
                        bestAnswerStreak: 0,
                        bestDayStreak: 0,
                        dailyGoal: currentGoal,
                        totalXp: 0
                    )
                )
            }
            return computeStreakSummaryLocked(db: db, now: Date(), metaOverride: nil)
        }
    }

    private func readDayActivityLocked(db: OpaquePointer, dayKey: String, fallbackGoal: Int) -> FlashDayRow {
        var stmt: OpaquePointer?
        defer { sqlite3_finalize(stmt) }
        guard sqlite3_prepare_v2(
            db,
            "SELECT attempts, correctCount, xpEarned, goalTarget, goalMet FROM flash_activity_days WHERE dayKey = ?",
            -1,
            &stmt,
            nil
        ) == SQLITE_OK else {
            return FlashDayRow(attempts: 0, correctCount: 0, xpEarned: 0, goalTarget: fallbackGoal, goalMet: false)
        }
        sqlite3_bind_text(stmt, 1, dayKey, -1, transientDestructor)
        guard sqlite3_step(stmt) == SQLITE_ROW else {
            return FlashDayRow(attempts: 0, correctCount: 0, xpEarned: 0, goalTarget: fallbackGoal, goalMet: false)
        }
        let attempts = Int(sqlite3_column_int(stmt, 0))
        let correct = Int(sqlite3_column_int(stmt, 1))
        let xp = Int(sqlite3_column_int(stmt, 2))
        let target = max(1, Int(sqlite3_column_int(stmt, 3)))
        let met = sqlite3_column_int(stmt, 4) != 0
        return FlashDayRow(attempts: attempts, correctCount: correct, xpEarned: xp, goalTarget: target, goalMet: met)
    }

    private func readAllDayActivitiesLocked(db: OpaquePointer, fallbackGoal: Int) -> [String: FlashDayRow] {
        var map: [String: FlashDayRow] = [:]
        var stmt: OpaquePointer?
        defer { sqlite3_finalize(stmt) }
        if sqlite3_prepare_v2(
            db,
            "SELECT dayKey, attempts, correctCount, xpEarned, goalTarget, goalMet FROM flash_activity_days",
            -1,
            &stmt,
            nil
        ) == SQLITE_OK {
            while sqlite3_step(stmt) == SQLITE_ROW {
                let key = columnString(stmt, 0)
                let attempts = Int(sqlite3_column_int(stmt, 1))
                let correct = Int(sqlite3_column_int(stmt, 2))
                let xp = Int(sqlite3_column_int(stmt, 3))
                let rawTarget = Int(sqlite3_column_int(stmt, 4))
                let target = rawTarget > 0 ? rawTarget : fallbackGoal
                let met = sqlite3_column_int(stmt, 5) != 0
                if !key.isEmpty && attempts > 0 {
                    map[key] = FlashDayRow(
                        attempts: attempts,
                        correctCount: correct,
                        xpEarned: xp,
                        goalTarget: target,
                        goalMet: met
                    )
                }
            }
        }
        return map
    }

    private func readFlashStreakMetaLocked(db: OpaquePointer) -> FlashMetaRow {
        var stmt: OpaquePointer?
        defer { sqlite3_finalize(stmt) }
        guard sqlite3_prepare_v2(
            db,
            "SELECT currentAnswerStreak, bestAnswerStreak, bestDayStreak, dailyGoal, totalXp FROM flash_streak_meta WHERE id = 1",
            -1,
            &stmt,
            nil
        ) == SQLITE_OK,
              sqlite3_step(stmt) == SQLITE_ROW else {
            return FlashMetaRow(
                currentAnswerStreak: 0,
                bestAnswerStreak: 0,
                bestDayStreak: 0,
                dailyGoal: FlashStreakSummary.defaultDailyGoal,
                totalXp: 0
            )
        }
        let goal = Int(sqlite3_column_int(stmt, 3))
        return FlashMetaRow(
            currentAnswerStreak: Int(sqlite3_column_int(stmt, 0)),
            bestAnswerStreak: Int(sqlite3_column_int(stmt, 1)),
            bestDayStreak: Int(sqlite3_column_int(stmt, 2)),
            dailyGoal: goal > 0 ? goal : FlashStreakSummary.defaultDailyGoal,
            totalXp: max(0, Int(sqlite3_column_int(stmt, 4)))
        )
    }

    private func saveFlashStreakMetaLocked(db: OpaquePointer, meta: FlashMetaRow) {
        let sql = """
        INSERT OR REPLACE INTO flash_streak_meta (id, currentAnswerStreak, bestAnswerStreak, bestDayStreak, dailyGoal, totalXp)
        VALUES (1, ?, ?, ?, ?, ?)
        """
        var stmt: OpaquePointer?
        defer { sqlite3_finalize(stmt) }
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return }
        sqlite3_bind_int(stmt, 1, Int32(meta.currentAnswerStreak))
        sqlite3_bind_int(stmt, 2, Int32(meta.bestAnswerStreak))
        sqlite3_bind_int(stmt, 3, Int32(meta.bestDayStreak))
        sqlite3_bind_int(stmt, 4, Int32(max(1, meta.dailyGoal)))
        sqlite3_bind_int(stmt, 5, Int32(max(0, meta.totalXp)))
        sqlite3_step(stmt)
    }

    private func computeStreakSummaryLocked(
        db: OpaquePointer,
        now: Date,
        metaOverride: FlashMetaRow?
    ) -> FlashStreakSummary {
        let calendar = Calendar.current
        let todayStart = calendar.startOfDay(for: now)
        let todayKey = Self.dayKey(for: todayStart, calendar: calendar)
        let meta = metaOverride ?? readFlashStreakMetaLocked(db: db)
        let dailyGoal = max(1, meta.dailyGoal)
        let daysMap = readAllDayActivitiesLocked(db: db, fallbackGoal: dailyGoal)

        func isGoalMetForKey(_ key: String) -> Bool {
            guard let row = daysMap[key] else { return false }
            if key == todayKey {
                return row.attempts >= dailyGoal
            }
            return row.attempts >= max(1, row.goalTarget)
        }

        let todayStats = daysMap[todayKey]
        let practicedToday = (todayStats?.attempts ?? 0) > 0
        let goalCompletedToday = isGoalMetForKey(todayKey)
        let yesterdayDate = calendar.date(byAdding: .day, value: -1, to: todayStart)
        let yesterdayKey = yesterdayDate.map { Self.dayKey(for: $0, calendar: calendar) }
        let practicedYesterday = yesterdayKey.flatMap { daysMap[$0]?.attempts }.map { $0 > 0 } ?? false

        var currentDayStreak = 0
        var cursor: Date? = goalCompletedToday ? todayStart : yesterdayDate
        while let date = cursor {
            let key = Self.dayKey(for: date, calendar: calendar)
            if isGoalMetForKey(key) {
                currentDayStreak += 1
                cursor = calendar.date(byAdding: .day, value: -1, to: date)
            } else {
                break
            }
        }

        let goalMetKeys = daysMap.keys.filter { isGoalMetForKey($0) }
        let sortedGoalDates = goalMetKeys
            .compactMap { Self.date(fromDayKey: $0, calendar: calendar) }
            .filter { $0 <= todayStart }
            .sorted()

        var longestRun = 0
        var activeRun = 0
        var previousDate: Date? = nil
        for date in sortedGoalDates {
            if let prev = previousDate,
               let expectedNext = calendar.date(byAdding: .day, value: 1, to: prev),
               calendar.isDate(expectedNext, inSameDayAs: date) {
                activeRun += 1
            } else {
                activeRun = 1
            }
            if activeRun > longestRun {
                longestRun = activeRun
            }
            previousDate = date
        }

        var lastBrokenStreak = 0
        if currentDayStreak == 0 && !goalCompletedToday, let latestGoalDate = sortedGoalDates.last {
            var brokenCursor: Date? = latestGoalDate
            while let date = brokenCursor {
                let key = Self.dayKey(for: date, calendar: calendar)
                if isGoalMetForKey(key) {
                    lastBrokenStreak += 1
                    brokenCursor = calendar.date(byAdding: .day, value: -1, to: date)
                } else {
                    break
                }
            }
        }

        let hasContinuousActivity = practicedToday || practicedYesterday
        let resolvedAnswerStreak = hasContinuousActivity ? meta.currentAnswerStreak : 0
        if metaOverride == nil && !hasContinuousActivity && meta.currentAnswerStreak > 0 {
            saveFlashStreakMetaLocked(
                db: db,
                meta: FlashMetaRow(
                    currentAnswerStreak: 0,
                    bestAnswerStreak: meta.bestAnswerStreak,
                    bestDayStreak: max(meta.bestDayStreak, longestRun),
                    dailyGoal: dailyGoal,
                    totalXp: meta.totalXp
                )
            )
        }

        let bestDayStreak = max(meta.bestDayStreak, longestRun, currentDayStreak)

        let symbols = calendar.shortWeekdaySymbols
        var recentDays: [FlashDayActivity] = []
        recentDays.reserveCapacity(7)
        for offset in stride(from: -6, through: 0, by: 1) {
            if let dayDate = calendar.date(byAdding: .day, value: offset, to: todayStart) {
                let key = Self.dayKey(for: dayDate, calendar: calendar)
                let wd = calendar.component(.weekday, from: dayDate)
                let label = (wd >= 1 && wd <= symbols.count) ? symbols[wd - 1] : ""
                let stats = daysMap[key]
                let isToday = (offset == 0)
                recentDays.append(
                    FlashDayActivity(
                        dayKey: key,
                        weekdayLabel: label,
                        attempts: stats?.attempts ?? 0,
                        correctCount: stats?.correctCount ?? 0,
                        xpEarned: stats?.xpEarned ?? 0,
                        goalTarget: isToday ? dailyGoal : (stats?.goalTarget ?? dailyGoal),
                        goalMet: isGoalMetForKey(key),
                        isToday: isToday
                    )
                )
            }
        }

        let summedDayXp = daysMap.values.reduce(0) { $0 + $1.xpEarned }
        let resolvedTotalXp = max(meta.totalXp, summedDayXp)

        return FlashStreakSummary(
            currentDayStreak: currentDayStreak,
            bestDayStreak: bestDayStreak,
            dailyGoal: dailyGoal,
            goalCompletedToday: goalCompletedToday,
            practicedToday: practicedToday,
            todayAttempts: todayStats?.attempts ?? 0,
            todayCorrect: todayStats?.correctCount ?? 0,
            todayXp: todayStats?.xpEarned ?? 0,
            totalXp: resolvedTotalXp,
            currentAnswerStreak: resolvedAnswerStreak,
            bestAnswerStreak: meta.bestAnswerStreak,
            totalGoalDays: goalMetKeys.count,
            totalActiveDays: daysMap.count,
            lastBrokenStreak: lastBrokenStreak,
            recentDays: recentDays
        )
    }

    private static func dayKey(for date: Date, calendar: Calendar = .current) -> String {
        let comps = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", comps.year ?? 0, comps.month ?? 1, comps.day ?? 1)
    }

    private static func date(fromDayKey dayKey: String, calendar: Calendar = .current) -> Date? {
        let parts = dayKey.split(separator: "-")
        guard parts.count == 3,
              let y = Int(parts[0]),
              let m = Int(parts[1]),
              let d = Int(parts[2]) else {
            return nil
        }
        var comps = DateComponents()
        comps.year = y
        comps.month = m
        comps.day = d
        return calendar.date(from: comps)
    }

    private func ensureCustomStacksTable() {
        guard let db else { return }
        let sql = """
        CREATE TABLE IF NOT EXISTS custom_stacks (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            title TEXT NOT NULL,
            mdc TEXT NOT NULL,
            direction TEXT NOT NULL,
            frameMode TEXT NOT NULL,
            createdAt REAL NOT NULL
        )
        """
        sqlite3_exec(db, sql, nil, nil, nil)
    }

    private func ensureFlashStatsTable() {
        guard let db else { return }
        let sql = """
        CREATE TABLE IF NOT EXISTS flash_stats (
            literalId INTEGER PRIMARY KEY,
            correctCount INTEGER NOT NULL DEFAULT 0,
            wrongCount INTEGER NOT NULL DEFAULT 0,
            lastPracticedAt REAL NOT NULL DEFAULT 0
        )
        """
        sqlite3_exec(db, sql, nil, nil, nil)
    }

    private func ensureColumn(db: OpaquePointer, table: String, column: String, definition: String) {
        var stmt: OpaquePointer?
        var exists = false
        if sqlite3_prepare_v2(db, "PRAGMA table_info(\(table))", -1, &stmt, nil) == SQLITE_OK {
            while sqlite3_step(stmt) == SQLITE_ROW {
                if columnString(stmt, 1) == column {
                    exists = true
                    break
                }
            }
        }
        sqlite3_finalize(stmt)
        if !exists {
            sqlite3_exec(db, "ALTER TABLE \(table) ADD COLUMN \(column) \(definition)", nil, nil, nil)
        }
    }

    private func ensureFlashStreakTables() {
        guard let db else { return }
        let daysSQL = """
        CREATE TABLE IF NOT EXISTS flash_activity_days (
            dayKey TEXT PRIMARY KEY,
            attempts INTEGER NOT NULL DEFAULT 0,
            correctCount INTEGER NOT NULL DEFAULT 0,
            xpEarned INTEGER NOT NULL DEFAULT 0,
            goalTarget INTEGER NOT NULL DEFAULT 20,
            goalMet INTEGER NOT NULL DEFAULT 0
        )
        """
        let metaSQL = """
        CREATE TABLE IF NOT EXISTS flash_streak_meta (
            id INTEGER PRIMARY KEY CHECK (id = 1),
            currentAnswerStreak INTEGER NOT NULL DEFAULT 0,
            bestAnswerStreak INTEGER NOT NULL DEFAULT 0,
            bestDayStreak INTEGER NOT NULL DEFAULT 0,
            dailyGoal INTEGER NOT NULL DEFAULT 20,
            totalXp INTEGER NOT NULL DEFAULT 0
        )
        """
        sqlite3_exec(db, daysSQL, nil, nil, nil)
        sqlite3_exec(db, metaSQL, nil, nil, nil)

        ensureColumn(db: db, table: "flash_activity_days", column: "xpEarned", definition: "INTEGER NOT NULL DEFAULT 0")
        ensureColumn(db: db, table: "flash_activity_days", column: "goalTarget", definition: "INTEGER NOT NULL DEFAULT 20")
        ensureColumn(db: db, table: "flash_activity_days", column: "goalMet", definition: "INTEGER NOT NULL DEFAULT 0")
        ensureColumn(db: db, table: "flash_streak_meta", column: "dailyGoal", definition: "INTEGER NOT NULL DEFAULT 20")
        ensureColumn(db: db, table: "flash_streak_meta", column: "totalXp", definition: "INTEGER NOT NULL DEFAULT 0")

        sqlite3_exec(
            db,
            "UPDATE flash_activity_days SET goalMet = 1 WHERE goalMet = 0 AND goalTarget > 0 AND attempts >= goalTarget",
            nil,
            nil,
            nil
        )
        sqlite3_exec(
            db,
            "UPDATE flash_activity_days SET xpEarned = correctCount * 10 WHERE xpEarned = 0 AND correctCount > 0",
            nil,
            nil,
            nil
        )

        var countStmt: OpaquePointer?
        var existingDaysCount: Int32 = 0
        if sqlite3_prepare_v2(db, "SELECT COUNT(*) FROM flash_activity_days", -1, &countStmt, nil) == SQLITE_OK,
           sqlite3_step(countStmt) == SQLITE_ROW {
            existingDaysCount = sqlite3_column_int(countStmt, 0)
        }
        sqlite3_finalize(countStmt)

        guard existingDaysCount == 0 else { return }

        var seedByDay: [String: (attempts: Int, correct: Int)] = [:]
        var statsStmt: OpaquePointer?
        if sqlite3_prepare_v2(db, "SELECT correctCount, wrongCount, lastPracticedAt FROM flash_stats WHERE lastPracticedAt > 0", -1, &statsStmt, nil) == SQLITE_OK {
            while sqlite3_step(statsStmt) == SQLITE_ROW {
                let c = Int(sqlite3_column_int(statsStmt, 0))
                let w = Int(sqlite3_column_int(statsStmt, 1))
                let ts = sqlite3_column_double(statsStmt, 2)
                if ts > 0 && (c + w) > 0 {
                    let key = Self.dayKey(for: Date(timeIntervalSince1970: ts))
                    let prev = seedByDay[key] ?? (0, 0)
                    seedByDay[key] = (prev.attempts + c + w, prev.correct + c)
                }
            }
        }
        sqlite3_finalize(statsStmt)

        guard !seedByDay.isEmpty else { return }
        let defGoal = FlashStreakSummary.defaultDailyGoal
        var insertStmt: OpaquePointer?
        if sqlite3_prepare_v2(db, "INSERT OR IGNORE INTO flash_activity_days (dayKey, attempts, correctCount, xpEarned, goalTarget, goalMet) VALUES (?, ?, ?, ?, ?, ?)", -1, &insertStmt, nil) == SQLITE_OK {
            for (dayKey, stats) in seedByDay {
                let met: Int32 = stats.attempts >= defGoal ? 1 : 0
                let xp: Int32 = Int32(stats.correct * 10)
                sqlite3_reset(insertStmt)
                sqlite3_clear_bindings(insertStmt)
                sqlite3_bind_text(insertStmt, 1, dayKey, -1, transientDestructor)
                sqlite3_bind_int(insertStmt, 2, Int32(stats.attempts))
                sqlite3_bind_int(insertStmt, 3, Int32(stats.correct))
                sqlite3_bind_int(insertStmt, 4, xp)
                sqlite3_bind_int(insertStmt, 5, Int32(defGoal))
                sqlite3_bind_int(insertStmt, 6, met)
                sqlite3_step(insertStmt)
            }
        }
        sqlite3_finalize(insertStmt)
    }

    private func queryEntries(sql: String, bindings: [String]) -> [HieroEntry] {
        guard let db else { return [] }
        var stmt: OpaquePointer?
        defer { sqlite3_finalize(stmt) }
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return [] }

        for (index, value) in bindings.enumerated() {
            sqlite3_bind_text(stmt, Int32(index + 1), value, -1, transientDestructor)
        }

        var results: [HieroEntry] = []
        while sqlite3_step(stmt) == SQLITE_ROW {
            let id = Int(sqlite3_column_int64(stmt, 0))
            let mdc = columnString(stmt, 1)
            let glyph = columnString(stmt, 2)
            let translit = columnString(stmt, 3)
            let translitRaw = columnString(stmt, 4)
            let translation = columnString(stmt, 5)
            let meaning = columnString(stmt, 6)
            let pos = columnString(stmt, 7)
            let csv = columnString(stmt, 8)
            let isFavorite = sqlite3_column_int(stmt, 9) != 0
            let codes = csv
                .split(separator: ",")
                .map { String($0).trimmingCharacters(in: .whitespaces) }
                .filter { !$0.isEmpty }

            results.append(
                HieroEntry(
                    id: id,
                    mdc: mdc,
                    glyph: glyph,
                    translit: translit,
                    translitRaw: translitRaw,
                    translation: translation,
                    meaning: meaning,
                    pos: pos,
                    gardinerCodes: codes,
                    isFavorite: isFavorite
                )
            )
        }
        return results
    }

    private func columnString(_ stmt: OpaquePointer?, _ index: Int32) -> String {
        guard let cString = sqlite3_column_text(stmt, index) else { return "" }
        return String(cString: cString)
    }
}
