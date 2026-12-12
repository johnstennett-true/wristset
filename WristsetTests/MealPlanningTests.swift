import SQLite3
import XCTest

final class MealPlanningTests: XCTestCase {
    private var url: URL!

    override func setUp() {
        url = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).sqlite")
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: url)
    }

    func testMealIngredientsAndPlannedMealsSurviveReopening() throws {
        let oats = Food(id: "custom:oats", name: "Oats", servingLabel: "1/2 cup",
                        perServing: Nutrients(calories: 150, protein: 5, carbs: 27, fat: 3))
        let berries = Food(id: "custom:berries", name: "Berries",
                           perServing: Nutrients(calories: 60, protein: 1, carbs: 14, fat: 0))
        let ingredients = [FoodIngredient(food: oats, servings: 2), FoodIngredient(food: berries, servings: 1)]
        let meal = Food(id: "custom:overnight-oats", name: "Overnight oats",
                        perServing: Nutrients(calories: 180, protein: 5.5, carbs: 34, fat: 3),
                        ingredients: ingredients)
        let plan = MealPlanEntry(date: Date(timeIntervalSince1970: 1_800_000_000),
                                 meal: .breakfast, food: meal, servings: 1.5)

        do {
            let db = try Database(url: url)
            try db.saveFood(meal)
            try db.saveMealPlan(plan)
        }

        let db = try Database(url: url)
        let savedMeal = try XCTUnwrap(db.loadFoods().first)
        XCTAssertEqual(savedMeal.ingredients, ingredients)
        XCTAssertEqual(savedMeal.ingredientsNutrition.calories, 360)
        let savedPlan = try XCTUnwrap(db.loadMealPlans().first)
        XCTAssertEqual(savedPlan.id, plan.id)
        XCTAssertEqual(savedPlan.meal, .breakfast)
        XCTAssertEqual(savedPlan.servings, 1.5)
        XCTAssertEqual(savedPlan.food.ingredients, ingredients)
        XCTAssertTrue(try db.loadFoodEntries().isEmpty)
        XCTAssertTrue(try db.loadActivityDays().isEmpty)
    }

    func testVersionSevenDatabaseMigratesToMealPlanning() throws {
        do {
            _ = try Database(url: url)
        }
        var handle: OpaquePointer?
        XCTAssertEqual(sqlite3_open(url.path, &handle), SQLITE_OK)
        for sql in ["ALTER TABLE foods DROP COLUMN ingredients_json",
                    "ALTER TABLE food_entries DROP COLUMN ingredients_json",
                    "DROP TABLE meal_plans",
                    "PRAGMA user_version = 7"] {
            XCTAssertEqual(sqlite3_exec(handle, sql, nil, nil, nil), SQLITE_OK, sql)
        }
        sqlite3_close(handle)

        let db = try Database(url: url)
        let food = Food(id: "custom:1", name: "Toast")
        try db.saveFood(food)
        let plan = MealPlanEntry(meal: .breakfast, food: food)
        try db.saveMealPlan(plan)
        XCTAssertEqual(try db.loadMealPlans().map(\.id), [plan.id])
    }
}
