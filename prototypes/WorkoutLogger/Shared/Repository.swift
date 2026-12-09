import Foundation

// All SQL for the app lives here. Everything is written to SQLite as it happens.
extension Database {

    // MARK: Settings

    func setting(_ key: String) -> String? {
        (try? query("SELECT value FROM settings WHERE key = ?", [key]) { $0.text(0) })?.first
    }

    func setSetting(_ key: String, _ value: String) {
        try? run("INSERT INTO settings(key, value) VALUES(?, ?) ON CONFLICT(key) DO UPDATE SET value = excluded.value",
                 [key, value])
    }

    // MARK: Templates

    func loadTemplates() throws -> [WorkoutTemplate] {
        var templates = try query("SELECT id, name FROM templates ORDER BY position") {
            WorkoutTemplate(id: $0.uuid(0), name: $0.text(1))
        }
        let rows: [(UUID, TemplateExercise)] = try query(
            "SELECT template_id, id, name, target_sets, target_reps, starting_weight_kg FROM template_exercises ORDER BY template_id, position"
        ) { r in
            (r.uuid(0), TemplateExercise(id: r.uuid(1), name: r.text(2), targetSets: r.int(3),
                                         targetReps: r.int(4), startingWeightKg: r.double(5)))
        }
        let grouped = Dictionary(grouping: rows, by: { $0.0 }).mapValues { $0.map { $0.1 } }
        for i in templates.indices { templates[i].exercises = grouped[templates[i].id] ?? [] }
        return templates
    }

    func saveTemplates(_ templates: [WorkoutTemplate]) throws {
        try transaction {
            try run("DELETE FROM templates")   // cascades to template_exercises
            for (i, t) in templates.enumerated() {
                try run("INSERT INTO templates(id, name, position) VALUES(?, ?, ?)", [t.id, t.name, i])
                for (j, e) in t.exercises.enumerated() {
                    try run("""
                        INSERT INTO template_exercises(id, template_id, name, target_sets, target_reps, starting_weight_kg, position)
                        VALUES(?, ?, ?, ?, ?, ?, ?)
                        """, [e.id, t.id, e.name, e.targetSets, e.targetReps, e.startingWeightKg, j])
                }
            }
        }
    }

    // MARK: Sessions — writing

    /// Inserts (or fully replaces) a session with its exercises and sets.
    func insertSession(_ s: WorkoutSession, exercises: [TemplateExercise], draft: Bool, synced: Bool = true) throws {
        try transaction {
            try run("DELETE FROM sessions WHERE id = ?", [s.id])
            try run("""
                INSERT INTO sessions(id, name, start_date, end_date, is_draft, saved_to_health, health_uuid, energy_kcal, avg_heart_rate, synced)
                VALUES(?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                """, [s.id, s.name, s.startDate, s.endDate, draft, s.savedToHealth, s.healthUUID,
                      s.energyKcal, s.avgHeartRate, synced])
            for e in exercises { try insertSessionExercise(e, sessionID: s.id) }
            for set in s.sets { try insertSet(set, sessionID: s.id) }
        }
    }

    func insertSessionExercise(_ e: TemplateExercise, sessionID: UUID) throws {
        try run("""
            INSERT OR IGNORE INTO session_exercises(id, session_id, name, target_sets, target_reps, starting_weight_kg, position)
            VALUES(?, ?, ?, ?, ?, ?, (SELECT COUNT(*) FROM session_exercises WHERE session_id = ?))
            """, [e.id, sessionID, e.name, e.targetSets, e.targetReps, e.startingWeightKg, sessionID])
    }

    func insertSet(_ set: LoggedSet, sessionID: UUID) throws {
        try run("INSERT OR REPLACE INTO sets(id, session_id, exercise_name, reps, weight_kg, date) VALUES(?, ?, ?, ?, ?, ?)",
                [set.id, sessionID, set.exerciseName, set.reps, set.weightKg, set.date])
    }

    func deleteSet(id: UUID) throws { try run("DELETE FROM sets WHERE id = ?", [id]) }

    /// Turns a draft into a finished workout (or updates a finished one).
    func finalizeSession(_ s: WorkoutSession, synced: Bool = true) throws {
        try run("""
            UPDATE sessions SET name = ?, end_date = ?, is_draft = 0, saved_to_health = ?, health_uuid = ?,
                   energy_kcal = ?, avg_heart_rate = ?, synced = ? WHERE id = ?
            """, [s.name, s.endDate ?? Date(), s.savedToHealth, s.healthUUID, s.energyKcal, s.avgHeartRate, synced, s.id])
    }

    func markSynced(id: UUID) throws { try run("UPDATE sessions SET synced = 1 WHERE id = ?", [id]) }

    func deleteSession(id: UUID) throws { try run("DELETE FROM sessions WHERE id = ?", [id]) }

    // MARK: Sessions — reading

    private func loadSessions(_ condition: String, _ params: [Any?] = [], limit: Int? = nil) throws -> [WorkoutSession] {
        let limitSQL = limit.map { " LIMIT \($0)" } ?? ""
        var sessions = try query("""
            SELECT id, name, start_date, end_date, saved_to_health, health_uuid, energy_kcal, avg_heart_rate
            FROM sessions WHERE \(condition) ORDER BY start_date DESC\(limitSQL)
            """, params) { r in
            WorkoutSession(id: r.uuid(0), name: r.text(1), startDate: r.date(2), endDate: r.optDate(3), sets: [],
                           savedToHealth: r.bool(4), healthUUID: r.optUUID(5),
                           energyKcal: r.optDouble(6), avgHeartRate: r.optDouble(7))
        }
        guard !sessions.isEmpty else { return [] }
        let sets: [(UUID, LoggedSet)] = try query("""
            SELECT session_id, id, exercise_name, reps, weight_kg, date FROM sets
            WHERE session_id IN (SELECT id FROM sessions WHERE \(condition)) ORDER BY rowid
            """, params) { r in
            (r.uuid(0), LoggedSet(id: r.uuid(1), exerciseName: r.text(2), reps: r.int(3), weightKg: r.double(4), date: r.date(5)))
        }
        let grouped = Dictionary(grouping: sets, by: { $0.0 }).mapValues { $0.map { $0.1 } }
        for i in sessions.indices { sessions[i].sets = grouped[sessions[i].id] ?? [] }
        return sessions
    }

    func loadHistory() throws -> [WorkoutSession] { try loadSessions("is_draft = 0") }

    func unsyncedSessions() throws -> [WorkoutSession] { try loadSessions("is_draft = 0 AND synced = 0") }

    func sessionExists(id: UUID) -> Bool {
        ((try? query("SELECT 1 FROM sessions WHERE id = ?", [id]) { $0.int(0) }) ?? []).isEmpty == false
    }

    /// The most recent unfinished workout, if any (crash / kill recovery).
    func loadDraft() throws -> DraftWorkout? {
        guard let s = try loadSessions("is_draft = 1", limit: 1).first else { return nil }
        let ex = try query("""
            SELECT id, name, target_sets, target_reps, starting_weight_kg FROM session_exercises
            WHERE session_id = ? ORDER BY position
            """, [s.id]) {
            TemplateExercise(id: $0.uuid(0), name: $0.text(1), targetSets: $0.int(2), targetReps: $0.int(3), startingWeightKg: $0.double(4))
        }
        return DraftWorkout(session: s, exercises: ex)
    }

    // MARK: Progress & PRs

    func exerciseNames() throws -> [String] {
        try query("""
            SELECT s.exercise_name FROM sets s JOIN sessions ses ON ses.id = s.session_id
            WHERE ses.is_draft = 0 GROUP BY s.exercise_name ORDER BY MAX(s.date) DESC
            """) { $0.text(0) }
    }

    func progress(for exercise: String) throws -> [ProgressPoint] {
        try query("""
            SELECT ses.start_date, MAX(s.weight_kg * (1 + s.reps / 30.0)), MAX(s.weight_kg), SUM(s.weight_kg * s.reps)
            FROM sets s JOIN sessions ses ON ses.id = s.session_id
            WHERE ses.is_draft = 0 AND s.exercise_name = ? GROUP BY ses.id ORDER BY ses.start_date
            """, [exercise]) {
            ProgressPoint(date: $0.date(0), e1rmKg: $0.double(1), topWeightKg: $0.double(2), volumeKg: $0.double(3))
        }
    }

    func weeklyVolumes(calendar: Calendar = .current) throws -> [WeekVolume] {
        let rows = try query("""
            SELECT ses.start_date, SUM(s.weight_kg * s.reps) FROM sessions ses JOIN sets s ON s.session_id = ses.id
            WHERE ses.is_draft = 0 GROUP BY ses.id
            """) { ($0.date(0), $0.double(1)) }
        var byWeek: [Date: Double] = [:]
        for (d, v) in rows {
            let start = calendar.dateInterval(of: .weekOfYear, for: d)?.start ?? d
            byWeek[start, default: 0] += v
        }
        return byWeek.map { WeekVolume(weekStart: $0.key, volumeKg: $0.value) }.sorted { $0.weekStart < $1.weekStart }
    }

    /// Exercises where this session beat the best estimated 1RM from every *earlier* session.
    /// The first time an exercise is ever logged is not announced as a PR.
    func newPersonalRecords(for session: WorkoutSession) throws -> [PersonalRecord] {
        var best: [String: LoggedSet] = [:]
        for s in session.sets where s.weightKg > 0 {
            let e = Lifts.estimated1RM(weightKg: s.weightKg, reps: s.reps)
            if let cur = best[s.exerciseName], Lifts.estimated1RM(weightKg: cur.weightKg, reps: cur.reps) >= e { continue }
            best[s.exerciseName] = s
        }
        var records: [PersonalRecord] = []
        for (name, set) in best {
            let prior: Double? = try query("""
                SELECT MAX(s.weight_kg * (1 + s.reps / 30.0)) FROM sets s JOIN sessions ses ON ses.id = s.session_id
                WHERE ses.is_draft = 0 AND ses.id <> ? AND s.exercise_name = ?
                """, [session.id, name]) { $0.optDouble(0) }.first ?? nil
            let e1rm = Lifts.estimated1RM(weightKg: set.weightKg, reps: set.reps)
            if let prior, e1rm > prior + 0.0001 {
                records.append(PersonalRecord(exercise: name, weightKg: set.weightKg, reps: set.reps, e1rmKg: e1rm))
            }
        }
        return records.sorted { $0.exercise < $1.exercise }
    }

    // MARK: Export / backup

    func exportCSV() throws -> URL {
        let rows = try query("""
            SELECT ses.start_date, ses.name, s.exercise_name, s.reps, s.weight_kg FROM sets s
            JOIN sessions ses ON ses.id = s.session_id WHERE ses.is_draft = 0 ORDER BY ses.start_date, s.rowid
            """) { ($0.date(0), $0.text(1), $0.text(2), $0.int(3), $0.double(4)) }
        func esc(_ s: String) -> String { "\"" + s.replacingOccurrences(of: "\"", with: "\"\"") + "\"" }
        let iso = ISO8601DateFormatter()
        var csv = "date,workout,exercise,reps,weight_kg\n"
        for (d, w, e, r, kg) in rows { csv += "\(iso.string(from: d)),\(esc(w)),\(esc(e)),\(r),\(kg)\n" }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("workouts.csv")
        try csv.write(to: url, atomically: true, encoding: .utf8)
        return url
    }

    /// A consistent single-file copy of the whole database (safe while the app is running).
    func backupFile() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("workouts-backup.sqlite")
        try? FileManager.default.removeItem(at: url)
        try run("VACUUM INTO ?", [url.path])
        return url
    }
}
