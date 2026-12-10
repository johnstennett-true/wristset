import SQLite3
import XCTest

final class StreakStorageTests: XCTestCase {
    private var url: URL!

    override func setUp() {
        url = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).sqlite")
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: url)
    }

    private func entry(_ date: Date) -> FoodEntry {
        FoodEntry(date: date, food: Food(name: "Eggs"))
    }

    func testLoggingStampsADayOnceAndDeletingRemovesIt() throws {
        let db = try Database(url: url)
        var food = entry(Date())
        try db.saveFoodEntry(food)
        let today = try db.loadActivityDays()
        XCTAssertEqual(today, [Streak.dayNumber(Date())])

        // Editing keeps the day it was first logged on.
        food.date = Date(timeIntervalSinceNow: -5 * 86_400)
        try db.saveFoodEntry(food)
        XCTAssertEqual(try db.loadActivityDays(), today)

        try db.deleteFoodEntry(food.id)
        XCTAssertEqual(try db.loadActivityDays(), [])
    }

    func testWorkoutsAreStamped() throws {
        let db = try Database(url: url)
        let session = WorkoutSession(name: "A", sets: [LoggedSet(exerciseName: "Squat", reps: 5, weightKg: 60)])
        try db.saveHistory([session], replacing: [])
        XCTAssertEqual(try db.loadActivityDays(), [Streak.dayNumber(session.startDate)])
        try db.saveHistory([], replacing: [session])
        XCTAssertEqual(try db.loadActivityDays(), [])
    }

    func testScheduleHistoryKeepsOneRowPerDay() throws {
        let db = try Database(url: url)
        try db.saveSchedule([2: UUID()])
        try db.saveSchedule([2: UUID(), 4: UUID()])
        let eras = try db.loadScheduleHistory()
        XCTAssertEqual(eras, [ScheduleEra(from: 0, required: Streak.everyDay),
                              ScheduleEra(from: Streak.dayNumber(Date()), required: 0b1010)])
    }

    func testUpgradeBackfillsExistingData() throws {
        let logged = Date(timeIntervalSinceNow: -3 * 86_400)
        do {
            let db = try Database(url: url)
            try db.saveFoodEntry(entry(logged))
            try db.saveSchedule([2: UUID()])
        }
        // Put the file back to how version 5 left it.
        var handle: OpaquePointer?
        XCTAssertEqual(sqlite3_open(url.path, &handle), SQLITE_OK)
        XCTAssertEqual(sqlite3_exec(handle, """
            DROP TABLE activity_days; DROP TABLE schedule_history; PRAGMA user_version = 5
            """, nil, nil, nil), SQLITE_OK)
        sqlite3_close(handle)

        let db = try Database(url: url)
        XCTAssertEqual(try db.loadActivityDays(), [Streak.dayNumber(logged)])
        XCTAssertEqual(try db.loadScheduleHistory(), [ScheduleEra(from: 0, required: 0b10)])
    }
}
