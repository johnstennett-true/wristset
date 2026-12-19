import XCTest

final class WorkoutWidgetDataTests: XCTestCase {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        calendar.firstWeekday = 2
        return calendar
    }

    private func date(_ day: Int, hour: Int = 12) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 4, day: day, hour: hour))!
    }

    func testWeeklySummaryCountsOnlyFinishedWorkoutsInCurrentWeek() {
        let history = [
            WorkoutSession(name: "Monday", startDate: date(6), endDate: date(6)),
            WorkoutSession(name: "Tuesday", startDate: date(7), endDate: date(7)),
            WorkoutSession(name: "Unfinished", startDate: date(8)),
            WorkoutSession(name: "Last week", startDate: date(5), endDate: date(5)),
        ]
        let snapshot = WorkoutWidgetSnapshot.make(
            history: history,
            schedule: [:],
            templates: [],
            unit: .kg,
            weeklyWorkoutTarget: 4,
            now: date(8),
            calendar: calendar
        )

        XCTAssertEqual(snapshot.workoutsThisWeek(now: date(8), calendar: calendar), 2)
        XCTAssertEqual(snapshot.weeklyWorkoutTarget, 4)
        XCTAssertEqual(snapshot.weekDays(now: date(8), calendar: calendar).map(\.isActive),
                       [true, true, false, false, false, false, false])
    }

    func testUpcomingPlanSkipsTodayAfterAWorkoutHasBeenCompleted() {
        let today = calendar.component(.weekday, from: date(8))
        let tomorrow = calendar.component(.weekday, from: date(9))
        let todayTemplate = WorkoutTemplate(name: "Today's Plan")
        let tomorrowTemplate = WorkoutTemplate(name: "Upper Body")
        let snapshot = WorkoutWidgetSnapshot.make(
            history: [WorkoutSession(name: "Completed", startDate: date(8), endDate: date(8))],
            schedule: [today: todayTemplate.id, tomorrow: tomorrowTemplate.id],
            templates: [todayTemplate, tomorrowTemplate],
            unit: .kg,
            weeklyWorkoutTarget: nil,
            now: date(8),
            calendar: calendar
        )

        let next = snapshot.nextPlannedWorkout(now: date(8), calendar: calendar)
        XCTAssertEqual(next?.name, "Upper Body")
        XCTAssertEqual(next?.date, calendar.startOfDay(for: date(9)))
    }

    func testLiftSummaryTracksLatestPreviousAndAllTimeBest() throws {
        let history = [
            WorkoutSession(name: "Recent", startDate: date(8), endDate: date(8), sets: [
                LoggedSet(exerciseName: "Bench Press", reps: 5, weightKg: 62.5),
                LoggedSet(exerciseName: "bench press", reps: 3, weightKg: 60),
            ]),
            WorkoutSession(name: "Previous", startDate: date(6), endDate: date(6), sets: [
                LoggedSet(exerciseName: "BENCH PRESS", reps: 5, weightKg: 60),
            ]),
            WorkoutSession(name: "Personal Best", startDate: date(1), endDate: date(1), sets: [
                LoggedSet(exerciseName: "Bench Press", reps: 1, weightKg: 100),
            ]),
        ]
        let snapshot = WorkoutWidgetSnapshot.make(
            history: history,
            schedule: [:],
            templates: [],
            unit: .kg,
            weeklyWorkoutTarget: nil,
            now: date(8),
            calendar: calendar
        )
        let lift = try XCTUnwrap(snapshot.lifts.first { $0.id == "bench press" })

        XCTAssertEqual(lift.recentSessions.map(\.weightKg), [62.5, 60, 100])
        XCTAssertEqual(lift.bestKg, 100)
    }
}
