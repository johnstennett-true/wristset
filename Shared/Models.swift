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

    var totalVolumeKg: Double { sets.reduce(0) { $0 + Double($1.reps) * $1.weightKg } }
    var duration: TimeInterval { (endDate ?? Date()).timeIntervalSince(startDate) }
}
