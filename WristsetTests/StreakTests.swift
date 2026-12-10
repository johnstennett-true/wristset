import XCTest

final class StreakTests: XCTestCase {
    // Day 20_000 was a Friday (2024-10-04).
    private let friday = 20_000
    private let everyDay = [ScheduleEra(from: 0, required: Streak.everyDay)]
    /// Monday, Wednesday and Friday.
    private let mwf = [ScheduleEra(from: 0, required: Streak.requiredMask([2: UUID(), 4: UUID(), 6: UUID()]))]

    private func evaluate(_ days: [Int], _ eras: [ScheduleEra]? = nil, today: Int) -> StreakSnapshot {
        Streak.evaluate(active: Set(days), eras: eras ?? everyDay, today: today)
    }

    func testWeekdayOfDayNumber() {
        XCTAssertEqual(Streak.weekday(0), 5)
        XCTAssertEqual(Streak.weekday(friday), 6)
        XCTAssertEqual(Streak.weekday(-1), 4)
    }

    func testDayNumberUsesTheLocalDateAcrossDaylightSaving() {
        let zone = TimeZone(identifier: "America/Chicago")!
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = zone
        let before = cal.date(from: DateComponents(year: 2026, month: 3, day: 7, hour: 23, minute: 59))!
        let after = cal.date(from: DateComponents(year: 2026, month: 3, day: 8, hour: 23, minute: 59))!
        XCTAssertEqual(Streak.dayNumber(after, in: zone) - Streak.dayNumber(before, in: zone), 1)
        // Late evening in Chicago is already the next day in Tokyo.
        XCTAssertEqual(Streak.dayNumber(before, in: TimeZone(identifier: "Asia/Tokyo")!),
                       Streak.dayNumber(before, in: zone) + 1)
    }

    func testNothingLogged() {
        let s = evaluate([], today: friday)
        XCTAssertEqual(s.current, 0)
        XCTAssertEqual(s.best, 0)
        XCTAssertNil(s.broken)
    }

    func testTodayDoesNotBreakTheRun() {
        let s = evaluate([friday - 2, friday - 1], today: friday)
        XCTAssertEqual(s.current, 2)
        XCTAssertFalse(s.todayActive)
        XCTAssertEqual(s.deadline, friday)
    }

    func testMissedRequiredDayBreaks() {
        let s = evaluate([friday - 4, friday - 3, friday - 2], today: friday)
        XCTAssertEqual(s.current, 0)
        XCTAssertEqual(s.best, 3)
        XCTAssertEqual(s.broken, BrokenRun(length: 3, day: friday - 1))
    }

    func testRestDaysNeitherBreakNorCount() {
        // Monday and Wednesday logged; Tuesday and Thursday are rest days.
        let s = evaluate([friday - 4, friday - 2], mwf, today: friday)
        XCTAssertEqual(s.current, 2)
        XCTAssertTrue(s.todayRequired)
    }

    func testLoggingOnARestDayCounts() {
        XCTAssertEqual(evaluate([friday - 4, friday - 3, friday - 2], mwf, today: friday).current, 3)
    }

    func testEmptyScheduleRequiresEveryDay() {
        XCTAssertEqual(Streak.requiredMask([:]), Streak.everyDay)
    }

    func testScheduleChangeDoesNotRewriteThePast() {
        let days = [friday - 4, friday - 2]
        // Rest days applied when they were logged; every day is required from today.
        let eras = mwf + [ScheduleEra(from: friday, required: Streak.everyDay)]
        XCTAssertEqual(evaluate(days + [friday - 1], eras, today: friday).current, 3)
        XCTAssertEqual(evaluate(days, everyDay, today: friday).current, 0)
    }

    func testBackdatingJoinsTwoRuns() {
        let days = [friday - 3, friday - 2, friday]
        XCTAssertEqual(evaluate(days, today: friday).current, 1)
        XCTAssertEqual(evaluate(days + [friday - 1], today: friday).current, 4)
    }

    func testSomethingStampedTomorrowAfterTravelStillCounts() {
        let s = evaluate([friday, friday + 1], today: friday)
        XCTAssertEqual(s.current, 2)
        XCTAssertEqual(s.today, friday + 1)
    }

    func testWeekStates() {
        let week = evaluate([friday - 4, friday - 2], mwf, today: friday).week
        XCTAssertEqual(week.map(\.weekday), [1, 2, 3, 4, 5, 6, 7])
        XCTAssertEqual(week.map(\.state), [.empty, .done, .rest, .done, .rest, .pending, .empty])
    }

    // MARK: Celebrations

    func testFirstRunIsSeededSilently() {
        let s = evaluate(Array(friday - 9...friday), today: friday)
        let result = Streak.event(s, memory: nil)
        XCTAssertNil(result.event)
        XCTAssertEqual(result.memory.milestone, 7)
        XCTAssertNil(Streak.event(s, memory: result.memory).event)
    }

    func testOneTickPerDay() {
        let seeded = Streak.event(evaluate([], today: friday), memory: nil).memory
        let first = Streak.event(evaluate([friday], today: friday), memory: seeded)
        XCTAssertEqual(first.event, .tick(count: 1))
        XCTAssertNil(Streak.event(evaluate([friday], today: friday), memory: first.memory).event)
    }

    func testMilestoneReplacesTheTickAndDoesNotReplay() {
        let memory = StreakMemory(celebratedDay: friday - 1, milestone: 0)
        let s = evaluate(Array(friday - 2...friday), today: friday)
        let hit = Streak.event(s, memory: memory)
        XCTAssertEqual(hit.event, .milestone(3, count: 3))
        // Deleting today's entry and logging again.
        let deleted = Streak.event(evaluate(Array(friday - 2...friday - 1), today: friday), memory: hit.memory)
        XCTAssertNil(deleted.event)
        XCTAssertNil(Streak.event(s, memory: deleted.memory).event)
    }

    func testMilestonesComeAroundAgainOnANewRun() {
        let memory = StreakMemory(celebratedDay: friday - 10, milestone: 30)
        let s = evaluate(Array(friday - 2...friday), today: friday)
        XCTAssertEqual(Streak.event(s, memory: memory).event, .milestone(3, count: 3))
    }

    func testMilestoneReachedWhileAwayShowsNextTime() {
        let memory = StreakMemory(celebratedDay: friday - 2, milestone: 3)
        let s = evaluate(Array(friday - 7...friday - 1), today: friday)
        XCTAssertEqual(Streak.event(s, memory: memory).event, .milestone(7, count: 7))
    }

    func testMilestoneValues() {
        XCTAssertEqual(Streak.milestone(upTo: 2), 0)
        XCTAssertEqual(Streak.milestone(upTo: 99), 50)
        XCTAssertEqual(Streak.milestone(upTo: 800), 730)
        XCTAssertEqual(Streak.milestone(before: 7), 3)
        XCTAssertEqual(Streak.milestone(before: 3), 0)
    }

    func testBreakIsShownOnceAndOnlyForLongRuns() {
        let long = evaluate(Array(friday - 5...friday - 3), today: friday)
        XCTAssertEqual(Streak.unseenBreak(long, memory: StreakMemory())?.length, 3)
        XCTAssertNil(Streak.unseenBreak(long, memory: StreakMemory(brokenShown: friday - 2)))
        XCTAssertNil(Streak.unseenBreak(evaluate([friday - 3], today: friday), memory: StreakMemory()))
    }

    // MARK: Watch

    func testWatchSummary() {
        let summary = StreakSummary(asOf: .now, count: 4, lastActive: friday - 1, deadline: friday,
                                    required: Streak.everyDay)
        guard case .extended(let next) = summary.recordingWorkout(on: friday) else { return XCTFail() }
        XCTAssertEqual(next.count, 5)
        XCTAssertEqual(next.deadline, friday + 1)
        XCTAssertEqual(next.recordingWorkout(on: friday), .already(next))
        XCTAssertEqual(summary.recordingWorkout(on: friday + 1), .unknown)
        XCTAssertEqual(summary.current(on: friday), 4)
        XCTAssertNil(summary.current(on: friday + 1))
    }
}
