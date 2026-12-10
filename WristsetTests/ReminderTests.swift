import XCTest

final class ReminderTests: XCTestCase {
    private var calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/Chicago")!
        return calendar
    }()

    private let push = WorkoutTemplate(name: "Push Day")

    private func date(_ month: Int, _ day: Int, _ hour: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: month, day: day, hour: hour))!
    }

    /// Mondays only; 7 December 2026 is a Monday.
    private func plan(history: [WorkoutSession] = [], templates: [WorkoutTemplate]? = nil,
                      minutes: Int = 8 * 60, now: Date) -> [Reminder] {
        Reminders.plan(schedule: [2: push.id], templates: templates ?? [push], history: history,
                       minutes: minutes, now: now, calendar: calendar)
    }

    func testOnlyPlannedDaysInTheNextFourWeeksAtTheChosenTime() {
        let result = plan(minutes: 17 * 60 + 30, now: date(12, 7, 6))
        XCTAssertEqual(result.map(\.date.day), [7, 14, 21, 28])
        XCTAssertEqual(result.first?.date.hour, 17)
        XCTAssertEqual(result.first?.date.minute, 30)
        XCTAssertEqual(result.first?.workout, "Push Day")
    }

    func testATimeAlreadyPastTodayIsSkipped() {
        XCTAssertEqual(plan(now: date(12, 7, 9)).map(\.date.day), [14, 21, 28])
    }

    func testAFinishedWorkoutCancelsThatDayOnly() {
        let done = WorkoutSession(name: "Anything", startDate: date(12, 7, 6))
        XCTAssertEqual(plan(history: [done], now: date(12, 7, 7)).map(\.date.day), [14, 21, 28])
    }

    func testRenamedAndDeletedTemplates() {
        var renamed = push
        renamed.name = "Chest Day"
        XCTAssertEqual(plan(templates: [renamed], now: date(12, 7)).first?.workout, "Chest Day")
        XCTAssertTrue(plan(templates: [], now: date(12, 7)).isEmpty)
    }

    func testTheTimeHoldsAcrossADaylightSavingChange() {
        // US clocks move forward on 8 March 2026.
        let result = plan(now: date(3, 1))
        XCTAssertEqual(result.map(\.date.day), [2, 9, 16, 23])
        XCTAssertEqual(result.map(\.date.hour), [8, 8, 8, 8])
    }
}
