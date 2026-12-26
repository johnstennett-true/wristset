import Foundation

/// Days off that never break a streak: the US federal holidays, each on its own date rather than the weekday it is
/// observed on. Worked out by rule, so there is no list to update each year. Add or remove a line to change them.
enum Holidays {
    private static let utc: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        return calendar
    }()

    /// The holiday on a day number (see `Streak.dayNumber`), if there is one.
    static func name(on day: Int) -> String? {
        let date = Date(timeIntervalSince1970: Double(day) * 86_400)
        let month = utc.component(.month, from: date)
        let dayOfMonth = utc.component(.day, from: date)
        let isMonday = Streak.weekday(day) == 2
        let isThursday = Streak.weekday(day) == 5
        // 1 for the first of that weekday in the month, 2 for the second, and so on.
        let nth = (dayOfMonth - 1) / 7 + 1

        switch (month, dayOfMonth) {
        case (1, 1): return "New Year's Day"
        case (1, _) where isMonday && nth == 3: return "Martin Luther King Jr. Day"
        case (2, _) where isMonday && nth == 3: return "Presidents' Day"
        case (5, 25...31) where isMonday: return "Memorial Day"
        case (6, 19): return "Juneteenth"
        case (7, 4): return "Independence Day"
        case (9, _) where isMonday && nth == 1: return "Labor Day"
        case (10, _) where isMonday && nth == 2: return "Columbus Day"
        case (11, 11): return "Veterans Day"
        case (11, _) where isThursday && nth == 4: return "Thanksgiving"
        case (12, 25): return "Christmas Day"
        default: return nil
        }
    }
}
