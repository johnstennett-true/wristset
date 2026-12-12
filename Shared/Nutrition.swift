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
    /// "usda" for USDA FoodData Central, "off" for Open Food Facts, "custom" for foods the user made.
    var source: String = "custom"
    /// Weight of one serving in grams, when known. Older saved foods don't have it.
    var servingGrams: Double?
    /// Ingredients for a saved meal, each copied from My Foods.
    var ingredients: [FoodIngredient]? = nil

    /// Grams in one serving: the stored weight, else a "(240 g)" or "100 g" style amount in the label.
    var gramsPerServing: Double? {
        if let servingGrams, servingGrams > 0 { return servingGrams }
        return Food.grams(in: servingLabel)
    }

    /// The first gram amount in a serving description, such as 40 in "1 bar (40 g)", "40g" or "28 grams".
    static func grams(in text: String) -> Double? {
        guard let match = text.firstMatch(of: /(\d+(?:[.,]\d+)?)\s*(?:grams?|gr|g)\b/.ignoresCase()),
              let value = Double(match.1.replacingOccurrences(of: ",", with: ".")), value > 0 else { return nil }
        return value
    }

    /// This food with one serving weighing `grams`. When the old weight is known the nutrition is scaled to
    /// match, so calories per gram stay the same; otherwise the nutrition is kept as one serving.
    func withServingGrams(_ grams: Double) -> Food {
        guard grams > 0 else { return self }
        var food = self
        if let old = gramsPerServing, old > 0 {
            food.perServing = perServing * (grams / old)
        }
        food.servingGrams = grams
        // A label that is only a weight, like the "100 g" fallback, would now be wrong.
        if servingLabel.isPlainWeight {
            food.servingLabel = "\(grams.formatted(.number.precision(.fractionLength(0...1)).grouping(.never))) g"
        }
        return food
    }

    var ingredientsNutrition: Nutrients {
        ingredients?.reduce(.zero) { $0 + $1.food.perServing * $1.servings } ?? .zero
    }
}

struct FoodIngredient: Codable, Hashable, Identifiable {
    var id = UUID()
    var food: Food
    var servings: Double
}

extension String {
    /// True for a serving description that is only a weight, like "100 g".
    var isPlainWeight: Bool {
        wholeMatch(of: /\s*\d+(?:[.,]\d+)?\s*(?:grams?|gr|g)\s*/.ignoresCase()) != nil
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

/// A planned food, kept separate from the diary so planning doesn't count as eating.
struct MealPlanEntry: Codable, Identifiable, Hashable {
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
