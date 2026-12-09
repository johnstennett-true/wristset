import Foundation

enum WeightUnit: String, Codable, CaseIterable, Identifiable {
    case kg, lb
    var id: String { rawValue }
    var step: Double { self == .kg ? 2.5 : 5 }
    func display(fromKg kg: Double) -> Double { self == .kg ? kg : kg * 2.20462 }
    func toKg(_ value: Double) -> Double { self == .kg ? value : value / 2.20462 }
    func format(kg: Double) -> String {
        let v = (display(fromKg: kg) * 10).rounded() / 10
        return String(format: "%g %@", v, rawValue)
    }
}

struct TemplateExercise: Codable, Identifiable, Hashable {
    var id = UUID()
    var name: String
    var targetSets: Int = 3
    var targetReps: Int = 8
    var startingWeightKg: Double = 0
}

struct WorkoutTemplate: Codable, Identifiable, Hashable {
    var id = UUID()
    var name: String
    var exercises: [TemplateExercise] = []
}

struct LoggedSet: Codable, Identifiable, Hashable {
    var id = UUID()
    var exerciseName: String
    var reps: Int
    var weightKg: Double
    var date = Date()
}

struct WorkoutSession: Codable, Identifiable, Hashable {
    var id = UUID()
    var name: String
    var startDate = Date()
    var endDate: Date?
    var sets: [LoggedSet] = []
    /// True once an HKWorkout has been written to Apple Health (prevents duplicates).
    var savedToHealth = false
    /// UUID of the HKWorkout, so it can be removed from Health later.
    var healthUUID: UUID?
    var energyKcal: Double?
    var avgHeartRate: Double?

    var totalVolumeKg: Double { sets.reduce(0) { $0 + Double($1.reps) * $1.weightKg } }
    var duration: TimeInterval { (endDate ?? Date()).timeIntervalSince(startDate) }
}

/// An in-progress workout (persisted in SQLite so it survives the app being killed).
struct DraftWorkout: Identifiable, Equatable {
    var session: WorkoutSession
    var exercises: [TemplateExercise]
    var id: UUID { session.id }
}

struct PersonalRecord: Identifiable, Hashable {
    var exercise: String
    var weightKg: Double
    var reps: Int
    var e1rmKg: Double
    var id: String { exercise }
}

struct ProgressPoint: Identifiable, Hashable {
    var date: Date
    var e1rmKg: Double
    var topWeightKg: Double
    var volumeKg: Double
    var id: Date { date }
}

struct WeekVolume: Identifiable, Hashable {
    var weekStart: Date
    var volumeKg: Double
    var id: Date { weekStart }
}

enum Lifts {
    /// Epley estimated one-rep max.
    static func estimated1RM(weightKg: Double, reps: Int) -> Double { weightKg * (1 + Double(reps) / 30.0) }
}

extension TimeInterval {
    /// "1:05:09" or "12:30"
    var clock: String {
        let s = Int(self); let h = s / 3600, m = (s % 3600) / 60, sec = s % 60
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, sec) : String(format: "%d:%02d", m, sec)
    }
}
