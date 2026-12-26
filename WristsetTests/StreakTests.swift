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

    // MARK: Holidays

    // Christmas Day 2026 and New Year's Day 2027 are both Fridays.
    private let christmas = 20_812
    private let newYear = 20_819

    /// The holidays in a year, as "month/day name".
    private func holidays(in year: Int) -> [String] {
        let utc = TimeZone(secondsFromGMT: 0)!
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = utc
        let first = Streak.dayNumber(calendar.date(from: DateComponents(year: year, month: 1, day: 1))!, in: utc)
        return (first..<first + 365).compactMap { day in
            guard let name = Holidays.name(on: day) else { return nil }
            let date = Date(timeIntervalSince1970: Double(day) * 86_400)
            return "\(calendar.component(.month, from: date))/\(calendar.component(.day, from: date)) \(name)"
        }
    }

    func testHolidayDates() {
        XCTAssertEqual(holidays(in: 2026), [
            "1/1 New Year's Day", "1/19 Martin Luther King Jr. Day", "2/16 Presidents' Day", "5/25 Memorial Day",
            "6/19 Juneteenth", "7/4 Independence Day", "9/7 Labor Day", "10/12 Columbus Day", "11/11 Veterans Day",
            "11/26 Thanksgiving", "12/25 Christmas Day",
        ])
        XCTAssertEqual(holidays(in: 2027), [
            "1/1 New Year's Day", "1/18 Martin Luther King Jr. Day", "2/15 Presidents' Day", "5/31 Memorial Day",
            "6/19 Juneteenth", "7/4 Independence Day", "9/6 Labor Day", "10/11 Columbus Day", "11/11 Veterans Day",
            "11/25 Thanksgiving", "12/25 Christmas Day",
        ])
    }

    func testAMissedHolidayNeitherBreaksNorCounts() {
        let s = evaluate([christmas - 2, christmas - 1, christmas + 1], today: christmas + 1)
        XCTAssertEqual(s.current, 3)
        XCTAssertNil(s.broken)
    }

    func testLoggingOnAHolidayCounts() {
        XCTAssertEqual(evaluate([christmas - 1, christmas, christmas + 1], today: christmas + 1).current, 3)
    }

    func testTodayIsAHoliday() {
        let s = evaluate([christmas - 1], today: christmas)
        XCTAssertFalse(s.todayRequired)
        XCTAssertEqual(s.current, 1)
        XCTAssertEqual(s.deadline, christmas + 1)
    }

    func testAMissedDayNextToAHolidayStillBreaks() {
        let before = evaluate([christmas - 3, christmas - 2], today: christmas + 1)
        XCTAssertEqual(before.current, 0)
        XCTAssertEqual(before.broken, BrokenRun(length: 2, day: christmas - 1))
        let after = evaluate([christmas - 2, christmas - 1], today: christmas + 2)
        XCTAssertEqual(after.current, 0)
        XCTAssertEqual(after.broken, BrokenRun(length: 2, day: christmas + 1))
    }

    func testAHolidayNextToRestDays() {
        // Wednesday logged, then Thursday, Christmas and the weekend off; Monday is next.
        let s = evaluate([christmas - 2], mwf, today: christmas + 1)
        XCTAssertEqual(s.current, 1)
        XCTAssertEqual(s.deadline, christmas + 3)
        XCTAssertEqual(evaluate([christmas - 2], mwf, today: christmas + 4).broken,
                       BrokenRun(length: 1, day: christmas + 3))
    }

    func testHolidaysInARowOnAWeeklySchedule() {
        let fridays = [ScheduleEra(from: 0, required: Streak.requiredMask([6: UUID()]))]
        let s = evaluate([christmas - 7], fridays, today: newYear + 1)
        XCTAssertEqual(s.current, 1)
        XCTAssertEqual(s.deadline, newYear + 7)
    }

    func testPastHolidaysCountTowardTheBestStreak() {
        // Thanksgiving 2026 was missed in the middle of this run, which ended later.
        let thanksgiving = 20_783
        let days = Array(thanksgiving - 3...thanksgiving - 1) + Array(thanksgiving + 1...thanksgiving + 4)
        let s = evaluate(days, today: christmas)
        XCTAssertEqual(s.best, 7)
        XCTAssertEqual(s.broken, BrokenRun(length: 7, day: thanksgiving + 5))
    }

    func testTheWeekShowsAHolidayAheadAndAfterLoggingOnIt() {
        let ahead = evaluate([christmas - 4, christmas - 3], today: christmas - 2).week
        XCTAssertEqual(ahead.map(\.state), [.empty, .done, .done, .pending, .empty, .holiday, .empty])
        XCTAssertEqual(evaluate([christmas], today: christmas).week[5].state, .done)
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

    func testWatchSkipsAHolidayWhenItMovesTheDeadline() {
        let summary = StreakSummary(asOf: .now, count: 4, lastActive: christmas - 2, deadline: christmas - 1,
                                    required: Streak.everyDay)
        guard case .extended(let next) = summary.recordingWorkout(on: christmas - 1) else { return XCTFail() }
        XCTAssertEqual(next.deadline, christmas + 1)
        XCTAssertEqual(next.current(on: christmas + 1), 5)
    }
}
