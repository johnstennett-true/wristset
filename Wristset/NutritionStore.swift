import Foundation
import SwiftUI

/// Food log, saved foods and calorie goal. Shares the app's SQLite file; the workout store is untouched.
@MainActor
final class NutritionStore: ObservableObject {
    /// Newest first.
    @Published private(set) var entries: [FoodEntry] = []
    /// Custom and previously logged foods, most recently used first.
    @Published private(set) var foods: [Food] = []
    @Published var calorieGoal = 2000 {
        didSet { if calorieGoal != oldValue { write { try $0.saveCalorieGoal(calorieGoal) } } }
    }
    @Published var lastError: String?

    private var database: Database?

    init() {
        do {
            let db = try Database(url: WorkoutStore.databaseURL)
            entries = try db.loadFoodEntries()
            foods = try db.loadFoods()
            calorieGoal = try db.loadCalorieGoal()
            database = db
        } catch {
            lastError = "Couldn't open the food log: \(error.localizedDescription)"
        }
    }

    func entries(on day: Date) -> [FoodEntry] {
        entries.filter { Calendar.current.isDate($0.date, inSameDayAs: day) }
    }

    func total(on day: Date) -> Nutrients {
        entries(on: day).reduce(.zero) { $0 + $1.total }
    }

    /// Logs `servings` of `food`. The food is also remembered so it shows up under Recent.
    func log(_ food: Food, servings: Double, meal: Meal, on day: Date) {
        // Put it at the current time of day when logging today, and at noon on other days.
        let cal = Calendar.current
        let date = cal.isDateInToday(day) ? Date() : (cal.date(bySettingHour: 12, minute: 0, second: 0, of: day) ?? day)
        let entry = FoodEntry(date: date, meal: meal, food: food, servings: servings)
        entries.insert(entry, at: 0)
        entries.sort { $0.date > $1.date }
        remember(food)
        write { try $0.saveFoodEntry(entry) }
    }

    func update(_ entry: FoodEntry) {
        guard let i = entries.firstIndex(where: { $0.id == entry.id }) else { return }
        entries[i] = entry
        write { try $0.saveFoodEntry(entry) }
    }

    func delete(_ id: UUID) {
        entries.removeAll { $0.id == id }
        write { try $0.deleteFoodEntry(id) }
    }

    /// Adds or edits a food in "My Foods".
    func save(_ food: Food) {
        remember(food)
    }

    func deleteFood(_ id: String) {
        foods.removeAll { $0.id == id }
        write { try $0.deleteFood(id) }
    }

    private func remember(_ food: Food) {
        foods.removeAll { $0.id == food.id }
        foods.insert(food, at: 0)
        write { try $0.saveFood(food) }
    }

    private func write(_ body: (Database) throws -> Void) {
        guard let database else { return }
        do { try body(database) } catch { lastError = "Couldn't save: \(error.localizedDescription)" }
    }
}
