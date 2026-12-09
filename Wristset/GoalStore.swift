import Foundation
import SwiftUI

/// Goals and body-weight weigh-ins. Shares the app's SQLite file.
@MainActor
final class GoalStore: ObservableObject {
    @Published private(set) var goals: [Goal] = []
    /// Newest first.
    @Published private(set) var weighIns: [WeighIn] = []
    @Published var lastError: String?

    private var database: Database?
    private let nutrition: NutritionStore

    init(nutrition: NutritionStore) {
        self.nutrition = nutrition
        do {
            let db = try Database(url: WorkoutStore.databaseURL)
            goals = try db.loadGoals()
            weighIns = try db.loadWeighIns()
            database = db
        } catch {
            lastError = "Couldn't open goals: \(error.localizedDescription)"
        }
        // Calories were a plain setting before goals existed: adopt it as a goal once.
        if !goals.contains(where: { $0.kind == .calories }), nutrition.calorieGoal != 2000 {
            goals.append(Goal(kind: .calories, target: Double(nutrition.calorieGoal)))
            persist()
        }
        syncCalories()
    }

    func goal(_ kind: GoalKind) -> Goal? { goals.first { $0.kind == kind } }

    func liftGoals(for exercise: String) -> [Goal] {
        goals.filter { $0.kind == .lift && $0.name.caseInsensitiveCompare(exercise) == .orderedSame }
    }

    var latestWeight: Double? { weighIns.first?.kg }

    func progress(_ g: Goal, history: [WorkoutSession]) -> GoalProgress {
        GoalMath.progress(g, history: history, entries: nutrition.entries, weighIns: weighIns)
    }

    /// Adds a new goal or replaces the one with the same id.
    func save(_ goal: Goal) {
        if let i = goals.firstIndex(where: { $0.id == goal.id }) {
            goals[i] = goal
        } else {
            goals.append(goal)
        }
        persist()
        syncCalories()
    }

    func delete(_ id: UUID) {
        goals.removeAll { $0.id == id }
        persist()
    }

    func logWeight(kg: Double, on date: Date = Date()) {
        let w = WeighIn(date: date, kg: kg)
        weighIns.insert(w, at: 0)
        weighIns.sort { $0.date > $1.date }
        write { try $0.saveWeighIn(w) }
    }

    func deleteWeighIn(_ id: UUID) {
        weighIns.removeAll { $0.id == id }
        write { try $0.deleteWeighIn(id) }
    }

    /// The Nutrition tab reads its daily limit from `NutritionStore`, so keep it equal to the goal.
    private func syncCalories() {
        if let g = goal(.calories) { nutrition.calorieGoal = Int(g.target.rounded()) }
    }

    private func persist() { write { [goals] in try $0.saveGoals(goals) } }

    private func write(_ body: (Database) throws -> Void) {
        guard let database else { return }
        do { try body(database) } catch { lastError = "Couldn't save: \(error.localizedDescription)" }
    }
}
