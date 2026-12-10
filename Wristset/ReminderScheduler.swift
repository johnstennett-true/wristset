import UserNotifications

/// Keeps the iPhone's pending local notifications in step with the weekly schedule. Nothing leaves the device.
enum ReminderScheduler {
    static let enabledKey = "reminders.enabled"
    static let minutesKey = "reminders.minutes"
    static let defaultMinutes = 8 * 60
    /// Posted when reminders should be rebuilt for a reason the app can't observe, such as permission being granted.
    static let refreshRequested = Notification.Name("ReminderScheduler.refreshRequested")

    static var isEnabled: Bool { UserDefaults.standard.bool(forKey: enabledKey) }
    static var minutes: Int { UserDefaults.standard.object(forKey: minutesKey) as? Int ?? defaultMinutes }

    private static let identifiers = (0..<Reminders.days).map { "workout-reminder-\($0)" }

    /// Replaces all pending reminders. Without permission iOS refuses the new ones.
    static func refresh(schedule: WeeklySchedule, templates: [WorkoutTemplate], history: [WorkoutSession]) {
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: identifiers)
        guard isEnabled else { return }
        let plan = Reminders.plan(schedule: schedule, templates: templates, history: history, minutes: minutes)
        for (identifier, reminder) in zip(identifiers, plan) {
            let content = UNMutableNotificationContent()
            content.title = "Workout Reminder"
            content.body = "\(reminder.workout) is on today's schedule."
            content.sound = .default
            let trigger = UNCalendarNotificationTrigger(dateMatching: reminder.date, repeats: false)
            center.add(UNNotificationRequest(identifier: identifier, content: content, trigger: trigger))
        }
    }
}
