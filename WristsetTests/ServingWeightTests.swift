import SQLite3
import XCTest

final class ServingWeightTests: XCTestCase {
    private var url: URL!

    override func setUp() {
        url = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).sqlite")
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: url)
    }

    func testReadsGramsFromServingDescriptions() {
        XCTAssertEqual(Food.grams(in: "40 g"), 40)
        XCTAssertEqual(Food.grams(in: "1 bar (40 g)"), 40)
        XCTAssertEqual(Food.grams(in: "2 cookies (28g)"), 28)
        XCTAssertEqual(Food.grams(in: "1 scoop (31,5 G)"), 31.5)
        XCTAssertEqual(Food.grams(in: "30 grams"), 30)
        XCTAssertNil(Food.grams(in: "1 cup"))
        XCTAssertNil(Food.grams(in: "500mg"))
        XCTAssertNil(Food.grams(in: ""))
    }

    func testChangingServingWeightKeepsCaloriesPerGram() {
        let bar = Food(name: "Protein bar", servingLabel: "100 g",
                       perServing: Nutrients(calories: 400, protein: 50, carbs: 30, fat: 10), source: "off",
                       servingGrams: 100)
        let fixed = bar.withServingGrams(40)
        XCTAssertEqual(fixed.servingGrams, 40)
        XCTAssertEqual(fixed.gramsPerServing, 40)
        XCTAssertEqual(fixed.perServing.calories, 160, accuracy: 0.001)
        XCTAssertEqual(fixed.perServing.protein, 20, accuracy: 0.001)
        XCTAssertEqual(fixed.servingLabel, "40 g")
    }

    func testServingWeightOnAFoodWithoutOneKeepsItsNutrition() {
        let soup = Food(name: "Soup", perServing: Nutrients(calories: 200))
        let weighed = soup.withServingGrams(250)
        XCTAssertEqual(weighed.perServing.calories, 200)
        XCTAssertEqual(weighed.gramsPerServing, 250)
        XCTAssertEqual(weighed.servingLabel, "1 serving")
    }

    func testDescriptiveLabelIsKept() {
        let bar = Food(name: "Bar", servingLabel: "1 bar (40 g)", perServing: Nutrients(calories: 160))
        XCTAssertEqual(bar.withServingGrams(45).servingLabel, "1 bar (40 g)")
        XCTAssertEqual(bar.withServingGrams(45).gramsPerServing, 45)
    }

    func testServingWeightSurvivesReopening() throws {
        let food = Food(id: "custom:1", name: "Bar", servingLabel: "1 bar", perServing: Nutrients(calories: 160),
                        servingGrams: 40)
        do {
            let db = try Database(url: url)
            try db.saveFood(food)
            try db.saveFoodEntry(FoodEntry(food: food))
        }
        let db = try Database(url: url)
        XCTAssertEqual(try db.loadFoods().first?.servingGrams, 40)
        XCTAssertEqual(try db.loadFoodEntries().first?.food.servingGrams, 40)
    }

    func testOlderDatabaseGainsTheColumn() throws {
        do {
            let db = try Database(url: url)
            try db.saveFood(Food(id: "old", name: "Oats"))
        }
        // Turn it back into a version 6 database, before serving weights were stored.
        var handle: OpaquePointer?
        XCTAssertEqual(sqlite3_open(url.path, &handle), SQLITE_OK)
        for sql in ["ALTER TABLE foods DROP COLUMN serving_grams",
                    "ALTER TABLE food_entries DROP COLUMN serving_grams",
                    "PRAGMA user_version = 6"] {
            XCTAssertEqual(sqlite3_exec(handle, sql, nil, nil, nil), SQLITE_OK, sql)
        }
        sqlite3_close(handle)

        let db = try Database(url: url)
        XCTAssertNil(try db.loadFoods().first?.servingGrams)
        try db.saveFood(Food(id: "new", name: "Bar", servingGrams: 40))
        XCTAssertEqual(try db.loadFoods().first { $0.id == "new" }?.servingGrams, 40)
    }
}
