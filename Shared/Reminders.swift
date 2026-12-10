import Foundation

/// One workout reminder to be delivered on a particular date.
struct Reminder: Equatable {
    var date: DateComponents
    var workout: String
}

enum Reminders {
    /// How far ahead reminders are scheduled. iOS keeps at most 64 pending notifications.
    static let days = 28

    /// The reminders for the coming days. Rest days, times already past and days with a finished workout get none.
    /// `minutes` is the time of day, counted from midnight.
    static func plan(schedule: WeeklySchedule, templates: [WorkoutTemplate], history: [WorkoutSession],
                     minutes: Int, now: Date = Date(), calendar: Calendar = .current) -> [Reminder] {
        let today = calendar.startOfDay(for: now)
        return (0..<days).compactMap { offset in
            guard let day = calendar.date(byAdding: .day, value: offset, to: today),
                  let id = schedule[calendar.component(.weekday, from: day)],
                  let template = templates.first(where: { $0.id == id }),
                  let time = calendar.date(bySettingHour: minutes / 60, minute: minutes % 60, second: 0, of: day),
                  time > now,
                  !history.contains(where: { calendar.isDate($0.startDate, inSameDayAs: day) })
            else { return nil }
            let date = calendar.dateComponents([.calendar, .year, .month, .day, .hour, .minute], from: time)
            return Reminder(date: date, workout: template.name)
        }
    }
}
