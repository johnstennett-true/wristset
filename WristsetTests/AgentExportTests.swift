import XCTest

final class AgentExportTests: XCTestCase {
    private func date(_ iso: String) -> Date { ISO8601DateFormatter().date(from: iso)! }

    private func makeExport(sharingBody: Bool) -> AgentExport {
        let push = WorkoutTemplate(name: "Push Day", exercises: [
            TemplateExercise(name: "Bench Press", targetSets: 4, targetReps: 6, startingWeightKg: 80),
        ])
        let history = [
            WorkoutSession(name: "Push Day", startDate: date("2026-12-30T03:30:00Z"),
                           endDate: date("2026-12-30T04:15:00Z"), sets: [
                               LoggedSet(exerciseName: "Bench Press", reps: 5, weightKg: 80),
                               LoggedSet(exerciseName: "Bench Press", reps: 3, weightKg: 85),
                               LoggedSet(exerciseName: "Push-Up", reps: 20, weightKg: 0),
                           ]),
            WorkoutSession(name: "Full Body A", startDate: date("2026-12-26T16:00:00Z"),
                           endDate: date("2026-12-26T17:00:00Z"), sets: [
                               LoggedSet(exerciseName: "Back Squat", reps: 5, weightKg: 100),
                               LoggedSet(exerciseName: "Bench Press", reps: 8, weightKg: 77.5),
                           ]),
        ]
        let food = [
            FoodEntry(date: date("2026-12-30T14:00:00Z"), meal: .breakfast,
                      food: Food(name: "Eggs", perServing: Nutrients(calories: 70, protein: 6, carbs: 0.5, fat: 5)),
                      servings: 2),
            FoodEntry(date: date("2026-12-30T02:00:00Z"), meal: .dinner,
                      food: Food(name: "Rice", perServing: Nutrients(calories: 200, protein: 4, carbs: 45, fat: 0.5))),
        ]
        let current: [GoalKind: Double] = [.lift: 85, .custom: 4, .protein: 40]
        return AgentExport.make(
            history: history,
            templates: [push],
            schedule: [3: push.id, 5: UUID()],    // Thursday's template no longer exists.
            goals: [
                Goal(kind: .lift, name: "Bench Press", target: 100),
                Goal(kind: .custom, name: "Run", target: 10, unitLabel: "km"),
                Goal(kind: .protein, target: 150),
            ],
            current: { current[$0.kind] ?? 0 },
            streak: StreakSnapshot(current: 3, best: 12),
            unit: .lb,
            body: sharingBody ? (weighIns: [WeighIn(date: date("2026-12-29T13:00:00Z"), kg: 76.2)], food: food) : nil,
            now: date("2026-12-30T18:00:00Z"),
            timeZone: TimeZone(identifier: "America/Chicago")!
        )
    }

    /// The server's tests read the same file, so this is what keeps the app and the server in step.
    func testMatchesWhatTheServerExpects() throws {
        let url = try XCTUnwrap(Bundle(for: Self.self).url(forResource: "export", withExtension: "json"))
        let expected = try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? NSDictionary
        let made = try JSONSerialization.jsonObject(with: makeExport(sharingBody: true).encoded()) as? NSDictionary
        XCTAssertNotNil(expected)
        XCTAssertEqual(made, expected)
    }

    func testFoodAndBodyWeightStayOutUnlessShared() throws {
        let export = makeExport(sharingBody: false)
        XCTAssertNil(export.weighIns)
        XCTAssertNil(export.food)
        XCTAssertEqual(export.goals.map(\.kind), [.lift, .custom])
        XCTAssertEqual(export.workouts.count, 2)
    }
}
