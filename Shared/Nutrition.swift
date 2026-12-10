import Foundation

enum Meal: String, Codable, CaseIterable, Identifiable {
    case breakfast, lunch, dinner, snacks
    var id: String { rawValue }
    var title: String { rawValue.capitalized }
    var symbol: String {
        switch self {
        case .breakfast: "sunrise.fill"
        case .lunch: "sun.max.fill"
        case .dinner: "moon.stars.fill"
        case .snacks: "carrot.fill"
        }
    }

    /// A sensible default for the time of day.
    static var current: Meal {
        switch Calendar.current.component(.hour, from: Date()) {
        case 4..<11: .breakfast
        case 11..<15: .lunch
        case 15..<17: .snacks
        case 17..<22: .dinner
        default: .snacks
        }
    }
}

/// Nutrition for one serving of a food.
struct Nutrients: Codable, Hashable {
    var calories: Double = 0
    var protein: Double = 0
    var carbs: Double = 0
    var fat: Double = 0

    static let zero = Nutrients()
    static func + (a: Nutrients, b: Nutrients) -> Nutrients {
        Nutrients(calories: a.calories + b.calories, protein: a.protein + b.protein,
                  carbs: a.carbs + b.carbs, fat: a.fat + b.fat)
    }
    static func * (n: Nutrients, k: Double) -> Nutrients {
        Nutrients(calories: n.calories * k, protein: n.protein * k, carbs: n.carbs * k, fat: n.fat * k)
    }
}

/// A food that can be logged: a search result, a custom food or something eaten before.
struct Food: Codable, Identifiable, Hashable {
    var id: String = UUID().uuidString
    var name: String
    var brand: String = ""
    /// What one serving is, for example "1 cup (240 g)".
    var servingLabel: String = "1 serving"
    var perServing: Nutrients = .zero
    /// "off" for Open Food Facts, "custom" for foods the user made.
    var source: String = "custom"
    /// Weight of one serving in grams, when known. Older saved foods don't have it.
    var servingGrams: Double?

    /// Grams in one serving: the stored weight, else a "(240 g)" or "100 g" style amount in the label.
    var gramsPerServing: Double? {
        if let servingGrams, servingGrams > 0 { return servingGrams }
        guard let match = servingLabel.firstMatch(of: /(\d+(?:[.,]\d+)?)\s*g\b/),
              let value = Double(match.1.replacingOccurrences(of: ",", with: ".")), value > 0 else { return nil }
        return value
    }
}

/// One thing eaten. Values are copied from the food, so editing or deleting a food never rewrites history.
struct FoodEntry: Codable, Identifiable, Hashable {
    var id = UUID()
    var date = Date()
    var meal: Meal = .snacks
    var food: Food
    var servings: Double = 1

    var total: Nutrients { food.perServing * servings }
}

enum NutritionMath {
    /// Daily calorie totals for the `days` days ending today, oldest first.
    static func dailyCalories(_ entries: [FoodEntry], days: Int) -> [(day: Date, calories: Double)] {
        let cal = Calendar.current
        let today = cal.startOfDay(for: .now)
        var totals: [Date: Double] = [:]
        for e in entries { totals[cal.startOfDay(for: e.date), default: 0] += e.total.calories }
        return (0..<days).reversed().compactMap { offset in
            cal.date(byAdding: .day, value: -offset, to: today).map { ($0, totals[$0] ?? 0) }
        }
    }
}
