import Foundation

/// The copy of the user's data that AI agents can read, as the server expects it (server/src/export.ts).
/// Built only from what Wristset itself stores: heart rate and Apple Health data are never part of it.
struct AgentExport: Codable, Equatable {
    struct Workout: Codable, Equatable {
        struct LoggedSet: Codable, Equatable {
            var exercise: String
            var reps: Int
            var weightKg: Double
        }

        var name: String
        var start: Date
        var end: Date?
        var sets: [LoggedSet]
    }

    struct Template: Codable, Equatable {
        struct Exercise: Codable, Equatable {
            var name: String
            var sets: Int
            var reps: Int
            var weightKg: Double
        }

        var name: String
        var exercises: [Exercise]
    }

    struct PlannedDay: Codable, Equatable {
        /// `Calendar` weekday, 1 = Sunday.
        var weekday: Int
        var template: String
    }

    struct GoalStatus: Codable, Equatable {
        var kind: GoalKind
        var name: String
        var target: Double
        var current: Double
        /// Custom goals only.
        var unit: String?
    }

    struct Streak: Codable, Equatable {
        var current: Int
        var best: Int
    }

    struct Weight: Codable, Equatable {
        var at: Date
        var kg: Double
    }

    struct Eaten: Codable, Equatable {
        var at: Date
        var meal: Meal
        var name: String
        var servings: Double
        var calories: Double
        var protein: Double
        var carbs: Double
        var fat: Double
    }

    var wristsetExport = 1
    var exportedAt: Date
    var timeZone: String
    var unit: WeightUnit
    var streak: Streak
    var workouts: [Workout]
    var templates: [Template]
    var schedule: [PlannedDay]
    var goals: [GoalStatus]
    /// Nil unless the user also shares food and body weight.
    var weighIns: [Weight]?
    var food: [Eaten]?

    /// `history` and `body` are newest first, as the stores keep them. Leave `body` nil to keep food and body
    /// weight out, along with the goals that would give them away.
    static func make(
        history: [WorkoutSession],
        templates: [WorkoutTemplate],
        schedule: WeeklySchedule,
        goals: [Goal],
        current: (Goal) -> Double,
        streak: StreakSnapshot,
        unit: WeightUnit,
        body: (weighIns: [WeighIn], food: [FoodEntry])?,
        now: Date = Date(),
        timeZone: TimeZone = .current
    ) -> AgentExport {
        let shared = goals.filter { body != nil || ![.bodyWeight, .calories, .protein].contains($0.kind) }
        return AgentExport(
            exportedAt: now,
            timeZone: timeZone.identifier,
            unit: unit,
            streak: Streak(current: streak.current, best: streak.best),
            workouts: history.map { session in
                Workout(name: session.name, start: session.startDate, end: session.endDate, sets: session.sets.map {
                    Workout.LoggedSet(exercise: $0.exerciseName, reps: $0.reps, weightKg: $0.weightKg)
                })
            },
            templates: templates.map { template in
                Template(name: template.name, exercises: template.exercises.map {
                    Template.Exercise(name: $0.name, sets: $0.targetSets, reps: $0.targetReps,
                                      weightKg: $0.startingWeightKg)
                })
            },
            schedule: schedule.sorted { $0.key < $1.key }.compactMap { weekday, id in
                templates.first { $0.id == id }.map { PlannedDay(weekday: weekday, template: $0.name) }
            },
            goals: shared.map {
                GoalStatus(kind: $0.kind, name: $0.title, target: $0.target, current: current($0),
                           unit: $0.kind == .custom && !$0.unitLabel.isEmpty ? $0.unitLabel : nil)
            },
            weighIns: body?.weighIns.map { Weight(at: $0.date, kg: $0.kg) },
            food: body?.food.map { entry in
                let total = entry.total
                return Eaten(at: entry.date, meal: entry.meal, name: entry.food.name, servings: entry.servings,
                             calories: total.calories, protein: total.protein, carbs: total.carbs, fat: total.fat)
            }
        )
    }

    func encoded() throws -> Data {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        return try encoder.encode(self)
    }
}
