import Foundation

enum GoalKind: String, Codable, CaseIterable, Identifiable {
    case lift, bodyWeight, calories, protein, weeklyWorkouts, custom
    var id: String { rawValue }

    var title: String {
        switch self {
        case .lift: "Lift"
        case .bodyWeight: "Body Weight"
        case .calories: "Daily Calories"
        case .protein: "Daily Protein"
        case .weeklyWorkouts: "Workouts per Week"
        case .custom: "Custom"
        }
    }

    var symbol: String {
        switch self {
        case .lift: "dumbbell.fill"
        case .bodyWeight: "scalemass.fill"
        case .calories: "flame.fill"
        case .protein: "fish.fill"
        case .weeklyWorkouts: "calendar"
        case .custom: "target"
        }
    }

    /// Calories, protein and weekly workouts have one target each, so a second goal would just conflict.
    var isSingleton: Bool { self == .calories || self == .protein || self == .weeklyWorkouts }
}

/// Something the user is working toward. Weights (lift, body weight) are stored in kg.
struct Goal: Codable, Identifiable, Hashable {
    var id = UUID()
    var kind: GoalKind
    /// Lifts: the exercise. Custom: the goal's name.
    var name: String = ""
    var target: Double
    /// Where the user began. Used to measure progress toward a lift, body weight or custom goal.
    var start: Double = 0
    /// Custom goals only: the unit shown next to values, and the value the user last entered.
    var unitLabel: String = ""
    var manualCurrent: Double?
    var createdAt = Date()

    var title: String {
        switch kind {
        case .lift: name.isEmpty ? "Lift" : name
        case .custom: name.isEmpty ? "Custom Goal" : name
        default: kind.title
        }
    }
}

struct WeighIn: Codable, Identifiable, Hashable {
    var id = UUID()
    var date = Date()
    var kg: Double
}

/// Where a goal stands right now.
struct GoalProgress {
    var current: Double
    var target: Double
    var start: Double
    /// 0...1
    var fraction: Double
    var isMet: Bool
    /// Calories are a budget: being under is the point, so it never counts as "reached".
    var isBudget: Bool
}

enum GoalMath {
    static func progress(_ g: Goal, history: [WorkoutSession], entries: [FoodEntry], weighIns: [WeighIn]) -> GoalProgress {
        switch g.kind {
        case .lift:
            let best = bestLift(named: g.name, in: history) ?? g.start
            return toward(current: best, g: g)
        case .bodyWeight:
            let latest = weighIns.max { $0.date < $1.date }?.kg ?? g.start
            return toward(current: latest, g: g)
        case .custom:
            return toward(current: g.manualCurrent ?? g.start, g: g)
        case .calories:
            let eaten = todayNutrients(entries).calories
            return GoalProgress(current: eaten, target: g.target, start: 0,
                                fraction: ratio(eaten, g.target), isMet: false, isBudget: true)
        case .protein:
            let eaten = todayNutrients(entries).protein
            return GoalProgress(current: eaten, target: g.target, start: 0,
                                fraction: ratio(eaten, g.target), isMet: eaten >= g.target, isBudget: false)
        case .weeklyWorkouts:
            let count = Double(history.filter { $0.endDate != nil && Calendar.current.isDate($0.startDate, equalTo: .now, toGranularity: .weekOfYear) }.count)
            return GoalProgress(current: count, target: g.target, start: 0,
                                fraction: ratio(count, g.target), isMet: count >= g.target, isBudget: false)
        }
    }

    /// Heaviest weight logged for the exercise, in kg.
    static func bestLift(named name: String, in history: [WorkoutSession]) -> Double? {
        history.flatMap(\.sets)
            .filter { $0.exerciseName.caseInsensitiveCompare(name) == .orderedSame }
            .map(\.weightKg).max()
    }

    private static func todayNutrients(_ entries: [FoodEntry]) -> Nutrients {
        entries.filter { Calendar.current.isDateInToday($0.date) }.reduce(.zero) { $0 + $1.total }
    }

    private static func ratio(_ value: Double, _ target: Double) -> Double {
        target > 0 ? min(max(value / target, 0), 1) : 0
    }

    /// Works for goals that go up (a lift) and down (losing weight) alike.
    private static func toward(current: Double, g: Goal) -> GoalProgress {
        let span = g.target - g.start
        let met = span >= 0 ? current >= g.target : current <= g.target
        let fraction = met ? 1 : (span == 0 ? 0 : min(max((current - g.start) / span, 0), 1))
        return GoalProgress(current: current, target: g.target, start: g.start,
                            fraction: fraction, isMet: met, isBudget: false)
    }
}
