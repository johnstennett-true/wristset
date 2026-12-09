import XCTest

final class DatabaseTests: XCTestCase {
    private var url: URL!
    private var db: Database!

    override func setUp() {
        url = FileManager.default.temporaryDirectory.appendingPathComponent("test-\(UUID().uuidString).sqlite")
        db = Database(url: url)
        XCTAssertNil(db.openError)
    }
    override func tearDown() { db = nil; try? FileManager.default.removeItem(at: url) }

    private func finished(_ name: String, daysAgo: Int, sets: [(String, Int, Double)]) throws -> WorkoutSession {
        let start = Date().addingTimeInterval(-Double(daysAgo) * 86400)
        var s = WorkoutSession(name: name, startDate: start, endDate: start.addingTimeInterval(3600))
        s.sets = sets.map { LoggedSet(exerciseName: $0.0, reps: $0.1, weightKg: $0.2, date: start) }
        try db.insertSession(s, exercises: [], draft: false)
        return s
    }

    func testTemplatesRoundTripAndPersistAcrossReopen() throws {
        let t = WorkoutTemplate(name: "Push", exercises: [TemplateExercise(name: "Bench", targetSets: 4, targetReps: 6, startingWeightKg: 50)])
        try db.saveTemplates([t])
        let reopened = Database(url: url)          // simulates an app relaunch
        XCTAssertEqual(try reopened.loadTemplates(), [t])
    }

    func testDraftSurvivesRelaunchAndIsNotInHistory() throws {
        let ex = TemplateExercise(name: "Squat")
        var s = WorkoutSession(name: "Legs")
        try db.insertSession(s, exercises: [ex], draft: true)
        let set = LoggedSet(exerciseName: "Squat", reps: 5, weightKg: 100)
        try db.insertSet(set, sessionID: s.id)
        s.sets = [set]

        let reopened = Database(url: url)
        let draft = try XCTUnwrap(reopened.loadDraft())
        XCTAssertEqual(draft.session.id, s.id)
        XCTAssertEqual(draft.session.sets.map(\.id), [set.id])
        XCTAssertEqual(draft.exercises.map(\.name), ["Squat"])
        XCTAssertTrue(try reopened.loadHistory().isEmpty)

        s.endDate = Date()
        try reopened.finalizeSession(s)
        XCTAssertNil(try reopened.loadDraft())
        XCTAssertEqual(try reopened.loadHistory().count, 1)
    }

    func testSameTemplateExerciseInTwoSessionsDoesNotCollide() throws {
        let ex = TemplateExercise(name: "Squat")
        try db.insertSession(WorkoutSession(name: "A"), exercises: [ex], draft: true)
        XCTAssertNoThrow(try db.insertSession(WorkoutSession(name: "B"), exercises: [ex], draft: true))
    }

    func testPersonalRecordsIgnoreFirstEverAndDrafts() throws {
        let first = try finished("W1", daysAgo: 7, sets: [("Squat", 5, 100)])
        XCTAssertTrue(try db.newPersonalRecords(for: first).isEmpty, "first time logging is not a PR")
        let second = try finished("W2", daysAgo: 0, sets: [("Squat", 5, 105), ("Bench", 5, 60)])
        let prs = try db.newPersonalRecords(for: second)
        XCTAssertEqual(prs.map(\.exercise), ["Squat"])
    }

    func testProgressAndCascadeDelete() throws {
        let a = try finished("W1", daysAgo: 7, sets: [("Squat", 5, 100)])
        _ = try finished("W2", daysAgo: 0, sets: [("Squat", 5, 105)])
        XCTAssertEqual(try db.progress(for: "Squat").count, 2)
        try db.deleteSession(id: a.id)
        XCTAssertEqual(try db.progress(for: "Squat").count, 1)
        XCTAssertEqual(try db.query("SELECT COUNT(*) FROM sets WHERE session_id = ?", [a.id]) { $0.int(0) }, [0])
    }

    func testUnsyncedTrackingAndBackup() throws {
        var s = WorkoutSession(name: "Watch")
        s.endDate = Date()
        try db.insertSession(s, exercises: [], draft: false, synced: false)
        XCTAssertEqual(try db.unsyncedSessions().count, 1)
        try db.markSynced(id: s.id)
        XCTAssertTrue(try db.unsyncedSessions().isEmpty)
        let backup = try db.backupFile()
        XCTAssertTrue(FileManager.default.fileExists(atPath: backup.path))
    }
}
