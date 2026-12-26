import Foundation

// The daily streak: a day counts when a workout is finished or any food is logged.
// Days are "day numbers" (civil days since 1970), stamped when an item is first saved.

/// Which weekdays need something logged, from day `from` onward. Bit `weekday - 1` is set for a required day.
struct ScheduleEra: Equatable {
    var from: Int
    var required: Int
}

enum DayState: Equatable {
    case done, rest, holiday, missed, pending
    /// Not reached yet, or before the first thing ever logged.
    case empty
}

struct WeekDayStatus: Equatable, Identifiable {
    var day: Int
    /// `Calendar` weekday, 1 = Sunday.
    var weekday: Int
    var state: DayState
    var isToday: Bool
    var id: Int { day }
}

struct BrokenRun: Equatable {
    var length: Int
    /// The required day that was missed.
    var day: Int
}

struct StreakSnapshot: Equatable {
    /// Days logged in the current run. Rest days and holidays neither add to it nor break it.
    var current = 0
    var best = 0
    var runStart: Int?
    var lastActive: Int?
    var today = 0
    var todayActive = false
    var todayRequired = true
    /// Logging on or before this day keeps the run going.
    var deadline = 0
    var broken: BrokenRun?
    var week: [WeekDayStatus] = []
}

/// What has already been celebrated, so nothing plays twice.
struct StreakMemory: Codable, Equatable {
    var celebratedDay = 0
    var milestone = 0
    /// The `BrokenRun.day` whose ending has been shown.
    var brokenShown: Int?
}

enum StreakEvent: Equatable {
    case tick(count: Int)
    case milestone(Int, count: Int)
}

enum Streak {
    static let everyDay = 0b111_1111
    private static let milestones = [3, 7, 14, 30, 50, 100, 365]

    static func dayNumber(_ date: Date, in zone: TimeZone = .current) -> Int {
        var local = Calendar(identifier: .gregorian)
        local.timeZone = zone
        let parts = local.dateComponents([.year, .month, .day], from: date)
        // Counted in UTC, where every day is the same length.
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = TimeZone(secondsFromGMT: 0)!
        let midnight = utc.date(from: parts) ?? date
        return Int((midnight.timeIntervalSince1970 / 86_400).rounded(.down))
    }

    /// `Calendar` weekday of a day number. Day 0 was a Thursday.
    static func weekday(_ day: Int) -> Int { ((day + 4) % 7 + 7) % 7 + 1 }

    /// With nothing scheduled every day is required, or an empty schedule would never break a streak.
    static func requiredMask(_ schedule: WeeklySchedule) -> Int {
        let mask = schedule.keys.reduce(0) { $0 | 1 << ($1 - 1) }
        return mask == 0 ? everyDay : mask
    }

    /// Holidays are never required, whatever is scheduled.
    static func isRequired(_ day: Int, mask: Int) -> Bool {
        mask & 1 << (weekday(day) - 1) != 0 && Holidays.name(on: day) == nil
    }

    static func mask(on day: Int, eras: [ScheduleEra]) -> Int {
        (eras.last { $0.from <= day } ?? eras.first)?.required ?? everyDay
    }

    /// Looks four weeks ahead: a Friday-only schedule can lose both Christmas and New Year's Day.
    static func nextRequired(from day: Int, mask: Int) -> Int {
        (day..<day + 28).first { isRequired($0, mask: mask) } ?? day
    }

    /// - Parameter eras: sorted by `from`.
    static func evaluate(active: Set<Int>, eras: [ScheduleEra], today: Int, firstWeekday: Int = 1) -> StreakSnapshot {
        // After flying west, something stamped "tomorrow" still counts.
        let today = max(today, min(active.max() ?? today, today + 1))
        var s = StreakSnapshot()
        s.today = today
        s.todayActive = active.contains(today)
        s.todayRequired = isRequired(today, mask: mask(on: today, eras: eras))

        let first = active.min()
        if let first, first <= today {
            for day in first...today {
                if active.contains(day) {
                    if s.current == 0 { s.runStart = day }
                    s.current += 1
                    s.best = max(s.best, s.current)
                    s.lastActive = day
                } else if day < today, isRequired(day, mask: mask(on: day, eras: eras)) {
                    if s.current > 0 { s.broken = BrokenRun(length: s.current, day: day) }
                    s.current = 0
                    s.runStart = nil
                }
            }
        }

        s.deadline = nextRequired(from: s.todayActive ? today + 1 : today, mask: mask(on: today, eras: eras))

        let weekStart = today - (weekday(today) - firstWeekday + 7) % 7
        s.week = (weekStart..<weekStart + 7).map { day in
            let state: DayState = if active.contains(day) && day <= today {
                .done
            } else if Holidays.name(on: day) != nil {
                .holiday
            } else if day > today || day < (first ?? today) {
                .empty
            } else if !isRequired(day, mask: mask(on: day, eras: eras)) {
                .rest
            } else if day == today {
                .pending
            } else {
                .missed
            }
            return WeekDayStatus(day: day, weekday: weekday(day), state: state, isToday: day == today)
        }
        return s
    }

    // MARK: Celebrations

    /// The largest milestone at or below `count`, or 0.
    static func milestone(upTo count: Int) -> Int {
        count >= 365 ? count / 365 * 365 : milestones.last { $0 <= count } ?? 0
    }

    static func milestone(before value: Int) -> Int { milestone(upTo: value - 1) }

    /// What to celebrate now, and the memory to save once it has been shown.
    static func event(_ s: StreakSnapshot, memory: StreakMemory?) -> (event: StreakEvent?, memory: StreakMemory) {
        // The first run after installing or updating: don't replay a backlog.
        guard var memory else {
            return (nil, StreakMemory(celebratedDay: s.lastActive ?? 0, milestone: milestone(upTo: s.current),
                                      brokenShown: s.broken?.day))
        }
        if let start = s.runStart, start > memory.celebratedDay { memory.milestone = 0 }

        let reached = milestone(upTo: s.current)
        if reached > memory.milestone {
            memory.milestone = reached
            memory.celebratedDay = max(memory.celebratedDay, s.lastActive ?? 0)
            return (.milestone(reached, count: s.current), memory)
        }
        if s.todayActive, memory.celebratedDay < s.today {
            memory.celebratedDay = s.today
            return (.tick(count: s.current), memory)
        }
        return (nil, memory)
    }

    /// A run worth mentioning has just ended and the user hasn't seen that yet.
    static func unseenBreak(_ s: StreakSnapshot, memory: StreakMemory?) -> BrokenRun? {
        guard s.current == 0, let broken = s.broken, broken.length >= 3, memory?.brokenShown != broken.day else {
            return nil
        }
        return broken
    }
}

// MARK: - Watch

/// The Watch has no history, so the iPhone sends it this.
struct StreakSummary: Codable, Equatable {
    var asOf: Date
    var count: Int
    var lastActive: Int?
    var deadline: Int
    var required: Int

    init(asOf: Date, count: Int, lastActive: Int?, deadline: Int, required: Int) {
        self.asOf = asOf
        self.count = count
        self.lastActive = lastActive
        self.deadline = deadline
        self.required = required
    }

    init(_ s: StreakSnapshot, required: Int, asOf: Date = Date()) {
        self.init(asOf: asOf, count: s.current, lastActive: s.lastActive, deadline: s.deadline, required: required)
    }

    /// The count if it is still alive on `day`.
    func current(on day: Int) -> Int? { count > 0 && day <= deadline ? count : nil }

    enum Update: Equatable {
        /// Something was already logged that day.
        case already(StreakSummary)
        case extended(StreakSummary)
        /// Too old to know: food logged on the iPhone may have kept the run alive.
        case unknown
    }

    func recordingWorkout(on day: Int) -> Update {
        if lastActive == day { return .already(self) }
        guard day <= deadline else { return .unknown }
        var next = self
        next.count += 1
        next.lastActive = day
        next.deadline = Streak.nextRequired(from: day + 1, mask: required)
        return .extended(next)
    }
}
