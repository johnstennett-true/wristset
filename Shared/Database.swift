import Foundation
import SQLite3

/// Local storage using the SQLite that ships with iOS and watchOS. Weights are stored in kg.
final class Database {
    struct Failure: LocalizedError {
        let errorDescription: String?
    }

    private enum Value {
        case text(String), int(Int), real(Double?)
    }

    /// True when this open created the database.
    private(set) var isNew = false
    private var handle: OpaquePointer?

    init(url: URL) throws {
        guard sqlite3_open(url.path, &handle) == SQLITE_OK else { throw failure() }
        try run("PRAGMA foreign_keys = ON")
        try migrate()
    }

    deinit { sqlite3_close(handle) }

    /// Add later schema changes as new `if version < n` steps.
    private func migrate() throws {
        let version = try query("PRAGMA user_version") { Int(sqlite3_column_int($0, 0)) }.first ?? 0
        if version < 1 {
            try createTables()
            isNew = true
        }
        if version < 2 { try createExercises() }
        if version < 3 { try createSchedule() }
        if version < 4 { try createNutrition() }
        if version < 5 { try createGoals() }
        if version < 6 { try createStreak() }
        if version < 7 { try addServingGrams() }
        if version < 8 { try addMealPlanning() }
    }

    private func createTables() throws {
        try transaction {
            try run("""
                CREATE TABLE templates (
                    id TEXT PRIMARY KEY, name TEXT NOT NULL, position INTEGER NOT NULL)
                """)
            try run("""
                CREATE TABLE template_exercises (
                    template_id TEXT NOT NULL REFERENCES templates(id) ON DELETE CASCADE,
                    id TEXT NOT NULL, name TEXT NOT NULL, target_sets INTEGER NOT NULL,
                    target_reps INTEGER NOT NULL, starting_weight_kg REAL NOT NULL, position INTEGER NOT NULL,
                    PRIMARY KEY (template_id, id))
                """)
            try run("""
                CREATE TABLE sessions (
                    id TEXT PRIMARY KEY, name TEXT NOT NULL, start_date REAL NOT NULL, end_date REAL)
                """)
            try run("""
                CREATE TABLE logged_sets (
                    session_id TEXT NOT NULL REFERENCES sessions(id) ON DELETE CASCADE,
                    id TEXT NOT NULL, exercise_name TEXT NOT NULL, reps INTEGER NOT NULL,
                    weight_kg REAL NOT NULL, date REAL NOT NULL, position INTEGER NOT NULL,
                    PRIMARY KEY (session_id, id))
                """)
            try run("CREATE TABLE settings (key TEXT PRIMARY KEY, value TEXT NOT NULL)")
            try run("PRAGMA user_version = 1")
        }
    }

    private func createExercises() throws {
        try transaction {
            try run("""
                CREATE TABLE exercises (
                    name TEXT PRIMARY KEY COLLATE NOCASE, muscle_group TEXT NOT NULL,
                    equipment TEXT NOT NULL, is_custom INTEGER NOT NULL DEFAULT 0)
                """)
            for exercise in ExerciseCatalog.all { try addExercise(exercise) }
            // Keep names typed before there was a library selectable.
            try run("""
                INSERT OR IGNORE INTO exercises
                SELECT trim(name), 'Other', 'Other', 1 FROM (
                    SELECT name FROM template_exercises UNION SELECT exercise_name FROM logged_sets)
                WHERE trim(name) NOT IN ('', 'Exercise')
                """)
            try run("PRAGMA user_version = 2")
        }
    }

    private func createSchedule() throws {
        try transaction {
            // No foreign key: saveTemplates rewrites every template, which would cascade and empty this.
            try run("CREATE TABLE schedule (weekday INTEGER PRIMARY KEY, template_id TEXT NOT NULL)")
            try run("PRAGMA user_version = 3")
        }
    }

    private func createNutrition() throws {
        try transaction {
            // Foods the user has made or eaten before, newest use first.
            try run("""
                CREATE TABLE foods (
                    id TEXT PRIMARY KEY, name TEXT NOT NULL, brand TEXT NOT NULL, serving_label TEXT NOT NULL,
                    calories REAL NOT NULL, protein REAL NOT NULL, carbs REAL NOT NULL, fat REAL NOT NULL,
                    source TEXT NOT NULL, last_used REAL NOT NULL)
                """)
            // Each entry keeps its own copy of the food, so history survives edits to the food.
            try run("""
                CREATE TABLE food_entries (
                    id TEXT PRIMARY KEY, date REAL NOT NULL, meal TEXT NOT NULL, servings REAL NOT NULL,
                    food_id TEXT NOT NULL, name TEXT NOT NULL, brand TEXT NOT NULL, serving_label TEXT NOT NULL,
                    calories REAL NOT NULL, protein REAL NOT NULL, carbs REAL NOT NULL, fat REAL NOT NULL,
                    source TEXT NOT NULL)
                """)
            try run("CREATE INDEX food_entries_date ON food_entries(date)")
            try run("PRAGMA user_version = 4")
        }
    }

    private func addServingGrams() throws {
        try transaction {
            // Weight of one serving in grams, so the Grams field works after a relaunch. NULL when unknown.
            // Skip a column that is already there, so re-running this on a file reset to an older version is safe.
            for table in ["foods", "food_entries"] {
                if try !hasColumn(table, "serving_grams") {
                    try run("ALTER TABLE \(table) ADD COLUMN serving_grams REAL")
                }
            }
            try run("PRAGMA user_version = 7")
        }
    }

    private func addMealPlanning() throws {
        try transaction {
            for table in ["foods", "food_entries"] {
                if try !hasColumn(table, "ingredients_json") {
                    try run("ALTER TABLE \(table) ADD COLUMN ingredients_json TEXT NOT NULL DEFAULT '[]'")
                }
            }
            try run("""
                CREATE TABLE IF NOT EXISTS meal_plans (
                    id TEXT PRIMARY KEY, date REAL NOT NULL, meal TEXT NOT NULL, servings REAL NOT NULL,
                    food_id TEXT NOT NULL, name TEXT NOT NULL, brand TEXT NOT NULL, serving_label TEXT NOT NULL,
                    calories REAL NOT NULL, protein REAL NOT NULL, carbs REAL NOT NULL, fat REAL NOT NULL,
                    source TEXT NOT NULL, serving_grams REAL, ingredients_json TEXT NOT NULL DEFAULT '[]')
                """)
            try run("CREATE INDEX IF NOT EXISTS meal_plans_date ON meal_plans(date)")
            try run("PRAGMA user_version = 8")
        }
    }

    private func createGoals() throws {
        try transaction {
            // Goals are small and vary by kind, so each is kept as JSON.
            try run("CREATE TABLE goals (id TEXT PRIMARY KEY, position INTEGER NOT NULL, json TEXT NOT NULL)")
            try run("CREATE TABLE weigh_ins (id TEXT PRIMARY KEY, date REAL NOT NULL, kg REAL NOT NULL)")
            try run("PRAGMA user_version = 5")
        }
    }

    private func createStreak() throws {
        try transaction {
            // The calendar day each workout or food was logged on, fixed when first saved so travel doesn't move it.
            try run("CREATE TABLE activity_days (id TEXT PRIMARY KEY, day INTEGER NOT NULL)")
            // Which weekdays needed logging, from each day the schedule changed, so edits don't rewrite the past.
            try run("CREATE TABLE schedule_history (from_day INTEGER PRIMARY KEY, required INTEGER NOT NULL)")
            let logged = try query("""
                SELECT id, date FROM food_entries UNION ALL SELECT id, start_date FROM sessions
                """) { row in (text(row, 0), date(row, 1)) }
            for (id, date) in logged { try stamp(id, date) }
            // The current schedule is all that is known about earlier weeks.
            try run("INSERT INTO schedule_history VALUES (0, ?)", [.int(Streak.requiredMask(try loadSchedule()))])
            try run("PRAGMA user_version = 6")
        }
    }

    // MARK: Streak

    private func stamp(_ id: String, _ date: Date) throws {
        try run("INSERT OR IGNORE INTO activity_days VALUES (?, ?)", [.text(id), .int(Streak.dayNumber(date))])
    }

    private func unstamp(_ id: UUID) throws {
        try run("DELETE FROM activity_days WHERE id = ?", [.text(id.uuidString)])
    }

    func loadActivityDays() throws -> Set<Int> {
        Set(try query("SELECT DISTINCT day FROM activity_days") { Int(sqlite3_column_int64($0, 0)) })
    }

    /// Oldest first.
    func loadScheduleHistory() throws -> [ScheduleEra] {
        try query("SELECT from_day, required FROM schedule_history ORDER BY from_day") { row in
            ScheduleEra(from: Int(sqlite3_column_int64(row, 0)), required: Int(sqlite3_column_int64(row, 1)))
        }
    }

    func loadStreakMemory() throws -> StreakMemory? { try loadSetting("streak_memory") }
    func saveStreakMemory(_ memory: StreakMemory) throws { try saveSetting("streak_memory", memory) }
    func loadStreakSummary() throws -> StreakSummary? { try loadSetting("streak_summary") }

    func saveStreakSummary(_ summary: StreakSummary?) throws {
        if let summary {
            try saveSetting("streak_summary", summary)
        } else {
            try run("DELETE FROM settings WHERE key = 'streak_summary'")
        }
    }

    private func loadSetting<T: Decodable>(_ key: String) throws -> T? {
        try query("SELECT value FROM settings WHERE key = ?", [.text(key)]) { text($0, 0) }
            .first.flatMap { try? JSONDecoder().decode(T.self, from: Data($0.utf8)) }
    }

    private func saveSetting<T: Encodable>(_ key: String, _ value: T) throws {
        let json = String(decoding: try JSONEncoder().encode(value), as: UTF8.self)
        try run("INSERT OR REPLACE INTO settings VALUES (?, ?)", [.text(key), .text(json)])
    }

    // MARK: Goals

    func loadGoals() throws -> [Goal] {
        try query("SELECT json FROM goals ORDER BY position") { text($0, 0) }
            .compactMap { try? JSONDecoder().decode(Goal.self, from: Data($0.utf8)) }
    }

    func saveGoals(_ goals: [Goal]) throws {
        try transaction {
            try run("DELETE FROM goals")
            for (position, g) in goals.enumerated() {
                let json = String(decoding: try JSONEncoder().encode(g), as: UTF8.self)
                try run("INSERT INTO goals VALUES (?, ?, ?)", [.text(g.id.uuidString), .int(position), .text(json)])
            }
        }
    }

    /// Newest first.
    func loadWeighIns() throws -> [WeighIn] {
        try query("SELECT id, date, kg FROM weigh_ins ORDER BY date DESC") { row in
            WeighIn(id: uuid(row, 0), date: date(row, 1), kg: sqlite3_column_double(row, 2))
        }
    }

    func saveWeighIn(_ w: WeighIn) throws {
        try run("INSERT OR REPLACE INTO weigh_ins VALUES (?, ?, ?)",
                [.text(w.id.uuidString), .real(w.date.timeIntervalSince1970), .real(w.kg)])
    }

    func deleteWeighIn(_ id: UUID) throws {
        try run("DELETE FROM weigh_ins WHERE id = ?", [.text(id.uuidString)])
    }

    // MARK: Nutrition

    /// Newest first.
    func loadFoodEntries() throws -> [FoodEntry] {
        try query("""
            SELECT id, date, meal, servings, food_id, name, brand, serving_label,
                   calories, protein, carbs, fat, source, serving_grams, ingredients_json
            FROM food_entries ORDER BY date DESC
            """) { row in
            FoodEntry(id: uuid(row, 0), date: date(row, 1), meal: Meal(rawValue: text(row, 2)) ?? .snacks,
                      food: Food(id: text(row, 4), name: text(row, 5), brand: text(row, 6), servingLabel: text(row, 7),
                                 perServing: Nutrients(calories: sqlite3_column_double(row, 8),
                                                       protein: sqlite3_column_double(row, 9),
                                                       carbs: sqlite3_column_double(row, 10),
                                                       fat: sqlite3_column_double(row, 11)),
                                 source: text(row, 12), servingGrams: optionalDouble(row, 13),
                                 ingredients: try decodeIngredients(text(row, 14))),
                      servings: sqlite3_column_double(row, 3))
        }
    }

    func saveFoodEntry(_ e: FoodEntry) throws {
        let n = e.food.perServing
        try transaction {
            try run("""
                INSERT OR REPLACE INTO food_entries (id, date, meal, servings, food_id, name, brand, serving_label,
                    calories, protein, carbs, fat, source, serving_grams, ingredients_json)
                VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                """,
                    [.text(e.id.uuidString), .real(e.date.timeIntervalSince1970), .text(e.meal.rawValue),
                     .real(e.servings), .text(e.food.id), .text(e.food.name), .text(e.food.brand),
                     .text(e.food.servingLabel), .real(n.calories), .real(n.protein), .real(n.carbs), .real(n.fat),
                     .text(e.food.source), .real(e.food.servingGrams), .text(try encodeIngredients(e.food.ingredients))])
            try stamp(e.id.uuidString, e.date)
        }
    }

    func deleteFoodEntry(_ id: UUID) throws {
        try transaction {
            try run("DELETE FROM food_entries WHERE id = ?", [.text(id.uuidString)])
            try unstamp(id)
        }
    }

    /// Most recently used first.
    func loadFoods() throws -> [Food] {
        try query("""
            SELECT id, name, brand, serving_label, calories, protein, carbs, fat, source, serving_grams
                   , ingredients_json
            FROM foods ORDER BY last_used DESC
            """) { row in
            Food(id: text(row, 0), name: text(row, 1), brand: text(row, 2), servingLabel: text(row, 3),
                 perServing: Nutrients(calories: sqlite3_column_double(row, 4), protein: sqlite3_column_double(row, 5),
                                       carbs: sqlite3_column_double(row, 6), fat: sqlite3_column_double(row, 7)),
                 source: text(row, 8), servingGrams: optionalDouble(row, 9),
                 ingredients: try decodeIngredients(text(row, 10)))
        }
    }

    func saveFood(_ f: Food, lastUsed: Date = Date()) throws {
        let n = f.perServing
        try run("""
            INSERT OR REPLACE INTO foods (id, name, brand, serving_label, calories, protein, carbs, fat, source,
                last_used, serving_grams, ingredients_json)
            VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
            """,
                [.text(f.id), .text(f.name), .text(f.brand), .text(f.servingLabel), .real(n.calories),
                 .real(n.protein), .real(n.carbs), .real(n.fat), .text(f.source),
                 .real(lastUsed.timeIntervalSince1970), .real(f.servingGrams),
                 .text(try encodeIngredients(f.ingredients))])
    }

    func deleteFood(_ id: String) throws {
        try run("DELETE FROM foods WHERE id = ?", [.text(id)])
    }

    /// Planned foods are copied so later changes to My Foods don't alter a saved plan.
    func loadMealPlans() throws -> [MealPlanEntry] {
        try query("""
            SELECT id, date, meal, servings, food_id, name, brand, serving_label,
                   calories, protein, carbs, fat, source, serving_grams, ingredients_json
            FROM meal_plans ORDER BY date, meal
            """) { row in
            MealPlanEntry(id: uuid(row, 0), date: date(row, 1), meal: Meal(rawValue: text(row, 2)) ?? .snacks,
                          food: Food(id: text(row, 4), name: text(row, 5), brand: text(row, 6),
                                     servingLabel: text(row, 7),
                                     perServing: Nutrients(calories: sqlite3_column_double(row, 8),
                                                           protein: sqlite3_column_double(row, 9),
                                                           carbs: sqlite3_column_double(row, 10),
                                                           fat: sqlite3_column_double(row, 11)),
                                     source: text(row, 12), servingGrams: optionalDouble(row, 13),
                                     ingredients: try decodeIngredients(text(row, 14))),
                          servings: sqlite3_column_double(row, 3))
        }
    }

    func saveMealPlan(_ entry: MealPlanEntry) throws {
        let n = entry.food.perServing
        try run("""
            INSERT OR REPLACE INTO meal_plans
                (id, date, meal, servings, food_id, name, brand, serving_label, calories, protein, carbs, fat,
                 source, serving_grams, ingredients_json)
            VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
            """,
                [.text(entry.id.uuidString), .real(entry.date.timeIntervalSince1970), .text(entry.meal.rawValue),
                 .real(entry.servings), .text(entry.food.id), .text(entry.food.name), .text(entry.food.brand),
                 .text(entry.food.servingLabel), .real(n.calories), .real(n.protein), .real(n.carbs), .real(n.fat),
                 .text(entry.food.source), .real(entry.food.servingGrams),
                 .text(try encodeIngredients(entry.food.ingredients))])
    }

    func deleteMealPlan(_ id: UUID) throws {
        try run("DELETE FROM meal_plans WHERE id = ?", [.text(id.uuidString)])
    }

    private func encodeIngredients(_ ingredients: [FoodIngredient]?) throws -> String {
        String(decoding: try JSONEncoder().encode(ingredients ?? []), as: UTF8.self)
    }

    private func decodeIngredients(_ json: String) throws -> [FoodIngredient]? {
        let ingredients = try JSONDecoder().decode([FoodIngredient].self, from: Data(json.utf8))
        return ingredients.isEmpty ? nil : ingredients
    }

    func loadCalorieGoal() throws -> Int {
        try query("SELECT value FROM settings WHERE key = 'calorie_goal'") { text($0, 0) }
            .first.flatMap { Int($0) } ?? 2000
    }

    func saveCalorieGoal(_ goal: Int) throws {
        try run("INSERT OR REPLACE INTO settings VALUES ('calorie_goal', ?)", [.text(String(goal))])
    }

    // MARK: Weekly schedule

    func loadSchedule() throws -> WeeklySchedule {
        let rows = try query("SELECT weekday, template_id FROM schedule") { row in
            (Int(sqlite3_column_int(row, 0)), uuid(row, 1))
        }
        return Dictionary(uniqueKeysWithValues: rows)
    }

    func saveSchedule(_ schedule: WeeklySchedule) throws {
        try transaction {
            try run("DELETE FROM schedule")
            for (day, id) in schedule {
                try run("INSERT INTO schedule VALUES (?, ?)", [.int(day), .text(id.uuidString)])
            }
            try run("INSERT OR REPLACE INTO schedule_history VALUES (?, ?)",
                    [.int(Streak.dayNumber(Date())), .int(Streak.requiredMask(schedule))])
        }
    }

    // MARK: Exercise library

    /// Alphabetical.
    func loadExercises() throws -> [Exercise] {
        try query("SELECT name, muscle_group, equipment, is_custom FROM exercises ORDER BY name") { row in
            Exercise(name: text(row, 0), group: MuscleGroup(rawValue: text(row, 1)) ?? .other,
                     equipment: text(row, 2), isCustom: sqlite3_column_int(row, 3) != 0)
        }
    }

    /// Does nothing if the name is already there, ignoring case.
    func addExercise(_ e: Exercise) throws {
        try run("INSERT OR IGNORE INTO exercises VALUES (?, ?, ?, ?)",
                [.text(e.name), .text(e.group.rawValue), .text(e.equipment), .int(e.isCustom ? 1 : 0)])
    }

    // MARK: Templates

    func loadTemplates() throws -> [WorkoutTemplate] {
        try query("SELECT id, name FROM templates ORDER BY position") { row in
            (uuid(row, 0), text(row, 1))
        }.map { id, name in
            let exercises = try query("""
                SELECT id, name, target_sets, target_reps, starting_weight_kg
                FROM template_exercises WHERE template_id = ? ORDER BY position
                """, [.text(id.uuidString)]) { row in
                TemplateExercise(id: uuid(row, 0), name: text(row, 1),
                                 targetSets: Int(sqlite3_column_int(row, 2)),
                                 targetReps: Int(sqlite3_column_int(row, 3)),
                                 startingWeightKg: sqlite3_column_double(row, 4))
            }
            return WorkoutTemplate(id: id, name: name, exercises: exercises)
        }
    }

    /// Templates are few and reorderable, so they are rewritten as a whole.
    func saveTemplates(_ templates: [WorkoutTemplate]) throws {
        try transaction {
            try run("DELETE FROM templates")
            for (position, t) in templates.enumerated() {
                try run("INSERT INTO templates VALUES (?, ?, ?)",
                        [.text(t.id.uuidString), .text(t.name), .int(position)])
                for (index, e) in t.exercises.enumerated() {
                    try run("INSERT INTO template_exercises VALUES (?, ?, ?, ?, ?, ?, ?)",
                            [.text(t.id.uuidString), .text(e.id.uuidString), .text(e.name), .int(e.targetSets),
                             .int(e.targetReps), .real(e.startingWeightKg), .int(index)])
                }
            }
        }
    }

    // MARK: History

    /// Newest first.
    func loadHistory() throws -> [WorkoutSession] {
        try query("SELECT id, name, start_date, end_date FROM sessions ORDER BY start_date DESC") { row in
            WorkoutSession(id: uuid(row, 0), name: text(row, 1), startDate: date(row, 2),
                           endDate: sqlite3_column_type(row, 3) == SQLITE_NULL ? nil : date(row, 3))
        }.map { session in
            var s = session
            s.sets = try query("""
                SELECT id, exercise_name, reps, weight_kg, date
                FROM logged_sets WHERE session_id = ? ORDER BY position
                """, [.text(s.id.uuidString)]) { row in
                LoggedSet(id: uuid(row, 0), exerciseName: text(row, 1), reps: Int(sqlite3_column_int(row, 2)),
                          weightKg: sqlite3_column_double(row, 3), date: date(row, 4))
            }
            return s
        }
    }

    /// Writes only the workouts that were added, changed or removed.
    func saveHistory(_ history: [WorkoutSession], replacing old: [WorkoutSession]) throws {
        let before = Dictionary(old.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let kept = Set(history.map(\.id))
        try transaction {
            for id in before.keys where !kept.contains(id) {
                try run("DELETE FROM sessions WHERE id = ?", [.text(id.uuidString)])
                try unstamp(id)
            }
            for s in history where before[s.id] != s {
                try run("DELETE FROM sessions WHERE id = ?", [.text(s.id.uuidString)])
                try run("INSERT INTO sessions VALUES (?, ?, ?, ?)",
                        [.text(s.id.uuidString), .text(s.name), .real(s.startDate.timeIntervalSince1970),
                         .real(s.endDate?.timeIntervalSince1970)])
                try stamp(s.id.uuidString, s.startDate)
                for (position, set) in s.sets.enumerated() {
                    try run("INSERT INTO logged_sets VALUES (?, ?, ?, ?, ?, ?, ?)",
                            [.text(s.id.uuidString), .text(set.id.uuidString), .text(set.exerciseName),
                             .int(set.reps), .real(set.weightKg), .real(set.date.timeIntervalSince1970),
                             .int(position)])
                }
            }
        }
    }

    // MARK: Settings

    func loadUnit() throws -> WeightUnit {
        try query("SELECT value FROM settings WHERE key = 'unit'") { text($0, 0) }
            .first.flatMap(WeightUnit.init(rawValue:)) ?? .kg
    }

    func saveUnit(_ unit: WeightUnit) throws {
        try run("INSERT OR REPLACE INTO settings VALUES ('unit', ?)", [.text(unit.rawValue)])
    }

    // MARK: Workout in progress

    func loadLive() throws -> LiveState {
        try query("SELECT value FROM settings WHERE key = 'live'") { text($0, 0) }
            .first.flatMap { try? JSONDecoder().decode(LiveState.self, from: Data($0.utf8)) } ?? LiveState()
    }

    func saveLive(_ state: LiveState) throws {
        let json = String(decoding: try JSONEncoder().encode(state), as: UTF8.self)
        try run("INSERT OR REPLACE INTO settings VALUES ('live', ?)", [.text(json)])
    }

    // MARK: SQLite plumbing

    private func failure() -> Failure {
        Failure(errorDescription: String(cString: sqlite3_errmsg(handle)))
    }

    private func query<T>(_ sql: String, _ values: [Value] = [], row: (OpaquePointer) throws -> T) throws -> [T] {
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(handle, sql, -1, &statement, nil) == SQLITE_OK, let statement else {
            throw failure()
        }
        defer { sqlite3_finalize(statement) }

        // SQLITE_TRANSIENT: SQLite copies the string before the call returns.
        let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
        for (i, value) in values.enumerated() {
            let index = Int32(i + 1)
            let status = switch value {
            case .text(let s): sqlite3_bind_text(statement, index, s, -1, transient)
            case .int(let n): sqlite3_bind_int64(statement, index, Int64(n))
            case .real(let d?): sqlite3_bind_double(statement, index, d)
            case .real(nil): sqlite3_bind_null(statement, index)
            }
            guard status == SQLITE_OK else { throw failure() }
        }

        var results: [T] = []
        while true {
            switch sqlite3_step(statement) {
            case SQLITE_ROW: results.append(try row(statement))
            case SQLITE_DONE: return results
            default: throw failure()
            }
        }
    }

    private func run(_ sql: String, _ values: [Value] = []) throws {
        _ = try query(sql, values) { _ in () }
    }

    private func transaction(_ body: () throws -> Void) throws {
        try run("BEGIN")
        do {
            try body()
            try run("COMMIT")
        } catch {
            try? run("ROLLBACK")
            throw error
        }
    }

    private func text(_ row: OpaquePointer, _ column: Int32) -> String {
        sqlite3_column_text(row, column).map { String(cString: $0) } ?? ""
    }

    private func hasColumn(_ table: String, _ column: String) throws -> Bool {
        try query("SELECT name FROM pragma_table_info(?)", [.text(table)]) { text($0, 0) }.contains(column)
    }

    private func optionalDouble(_ row: OpaquePointer, _ column: Int32) -> Double? {
        sqlite3_column_type(row, column) == SQLITE_NULL ? nil : sqlite3_column_double(row, column)
    }

    private func uuid(_ row: OpaquePointer, _ column: Int32) -> UUID {
        UUID(uuidString: text(row, column)) ?? UUID()
    }

    private func date(_ row: OpaquePointer, _ column: Int32) -> Date {
        Date(timeIntervalSince1970: sqlite3_column_double(row, column))
    }
}
