import Foundation

struct WidgetWorkoutDay: Codable, Equatable, Identifiable {
    var date: Date
    var volumeKg: Double
    var id: Date { date }
}

struct WidgetPlannedWorkout: Codable, Equatable, Identifiable {
    var weekday: Int
    var name: String
    var id: Int { weekday }
}

struct WidgetLiftPoint: Codable, Equatable {
    var date: Date
    var weightKg: Double
}

struct WidgetLiftSummary: Codable, Equatable, Identifiable {
    var name: String
    var recentSessions: [WidgetLiftPoint]
    var bestKg: Double
    var id: String { name.lowercased() }
}

struct WidgetUpcomingWorkout: Equatable {
    var date: Date
    var name: String
}

struct WidgetWeekDay: Equatable, Identifiable {
    var date: Date
    var isActive: Bool
    var id: Date { date }
}

struct WorkoutWidgetSnapshot: Codable, Equatable {
    var updatedAt: Date
    var unit: WeightUnit
    var weeklyWorkoutTarget: Int?
    var recentWorkouts: [WidgetWorkoutDay]
    var plannedWorkouts: [WidgetPlannedWorkout]
    var lifts: [WidgetLiftSummary]

    static func make(
        history: [WorkoutSession],
        schedule: WeeklySchedule,
        templates: [WorkoutTemplate],
        unit: WeightUnit,
        weeklyWorkoutTarget: Int?,
        now: Date = .now,
        calendar: Calendar = .current
    ) -> WorkoutWidgetSnapshot {
        let currentWeek = calendar.dateInterval(of: .weekOfYear, for: now)?.start
            ?? calendar.startOfDay(for: now)
        let firstIncludedWeek = calendar.date(byAdding: .weekOfYear, value: -5, to: currentWeek)
            ?? currentWeek
        let finished = history.filter { $0.endDate != nil }
        let recentWorkouts = finished
            .filter { $0.startDate >= firstIncludedWeek }
            .map { WidgetWorkoutDay(date: $0.startDate, volumeKg: $0.totalVolumeKg) }
            .sorted { $0.date < $1.date }

        var pointsByExercise: [String: (name: String, points: [WidgetLiftPoint])] = [:]
        for session in finished.sorted(by: { $0.startDate > $1.startDate }) {
            var bestInSession: [String: (name: String, weightKg: Double)] = [:]
            for set in session.sets {
                let key = set.exerciseName.lowercased()
                if bestInSession[key].map({ $0.weightKg >= set.weightKg }) != true {
                    bestInSession[key] = (set.exerciseName, set.weightKg)
                }
            }
            for (key, best) in bestInSession {
                pointsByExercise[key, default: (best.name, [])].points.append(
                    WidgetLiftPoint(date: session.startDate, weightKg: best.weightKg)
                )
            }
        }

        let lifts = pointsByExercise.map { key, value in
            let allPoints = value.points
            return WidgetLiftSummary(
                name: value.name,
                recentSessions: Array(allPoints.prefix(6)),
                bestKg: allPoints.map(\.weightKg).max() ?? 0
            )
        }
        .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }

        let templateNames = Dictionary(uniqueKeysWithValues: templates.map { ($0.id, $0.name) })
        let plannedWorkouts = schedule.compactMap { weekday, templateID in
            templateNames[templateID].map { WidgetPlannedWorkout(weekday: weekday, name: $0) }
        }
        .sorted { $0.weekday < $1.weekday }

        return WorkoutWidgetSnapshot(
            updatedAt: now,
            unit: unit,
            weeklyWorkoutTarget: weeklyWorkoutTarget.flatMap { $0 > 0 ? $0 : nil },
            recentWorkouts: recentWorkouts,
            plannedWorkouts: plannedWorkouts,
            lifts: lifts
        )
    }

    func workoutsThisWeek(now: Date = .now, calendar: Calendar = .current) -> Int {
        guard let interval = calendar.dateInterval(of: .weekOfYear, for: now) else { return 0 }
        return recentWorkouts.filter { interval.contains($0.date) }.count
    }

    func weekDays(now: Date = .now, calendar: Calendar = .current) -> [WidgetWeekDay] {
        let start = calendar.dateInterval(of: .weekOfYear, for: now)?.start
            ?? calendar.startOfDay(for: now)
        return (0..<7).compactMap { offset in
            guard let date = calendar.date(byAdding: .day, value: offset, to: start) else { return nil }
            let isActive = recentWorkouts.contains { calendar.isDate($0.date, inSameDayAs: date) }
            return WidgetWeekDay(date: date, isActive: isActive)
        }
    }

    func weeklyVolumes(now: Date = .now, calendar: Calendar = .current) -> [Double] {
        guard let currentWeek = calendar.dateInterval(of: .weekOfYear, for: now)?.start else {
            return Array(repeating: 0, count: 6)
        }
        return (-5...0).compactMap { offset in
            guard let start = calendar.date(byAdding: .weekOfYear, value: offset, to: currentWeek),
                  let end = calendar.date(byAdding: .weekOfYear, value: 1, to: start) else { return nil }
            return recentWorkouts
                .filter { $0.date >= start && $0.date < end }
                .reduce(0) { $0 + $1.volumeKg }
        }
    }

    func nextPlannedWorkout(now: Date = .now, calendar: Calendar = .current) -> WidgetUpcomingWorkout? {
        let today = calendar.startOfDay(for: now)
        for offset in 0..<7 {
            guard let date = calendar.date(byAdding: .day, value: offset, to: today) else { continue }
            if offset == 0, recentWorkouts.contains(where: { calendar.isDate($0.date, inSameDayAs: today) }) {
                continue
            }
            let weekday = calendar.component(.weekday, from: date)
            if let plan = plannedWorkouts.first(where: { $0.weekday == weekday }) {
                return WidgetUpcomingWorkout(date: date, name: plan.name)
            }
        }
        return nil
    }
}

enum WorkoutWidgetDataStore {
    static let appGroupIdentifier = "group.net.truelabsllc.wristset"
    private static let snapshotKey = "workout-widget-snapshot"

    static func save(_ snapshot: WorkoutWidgetSnapshot) throws {
        guard let defaults = UserDefaults(suiteName: appGroupIdentifier) else {
            throw Failure.unavailable
        }
        defaults.set(try JSONEncoder().encode(snapshot), forKey: snapshotKey)
    }

    static func load() -> WorkoutWidgetSnapshot? {
        guard let defaults = UserDefaults(suiteName: appGroupIdentifier) else {
            NSLog("Workout widget App Group is unavailable.")
            return nil
        }
        guard let data = defaults.data(forKey: snapshotKey) else { return nil }
        do {
            return try JSONDecoder().decode(WorkoutWidgetSnapshot.self, from: data)
        } catch {
            NSLog("Couldn't read workout widget data: %@", error.localizedDescription)
            return nil
        }
    }

    private enum Failure: LocalizedError {
        case unavailable

        var errorDescription: String? {
            "The shared widget data container is unavailable."
        }
    }
}
