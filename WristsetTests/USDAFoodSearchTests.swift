import XCTest

/// Parses saved FoodData Central search responses, so the shape is checked without a network or an API key.
final class USDAFoodSearchTests: XCTestCase {
    private func foods(_ json: String) throws -> [Food] {
        try FoodSearch.usdaFoods(from: Data(json.utf8))
    }

    func testBrandedFoodUsesTheLabelServing() throws {
        let result = try foods("""
        {"totalHits": 1, "foods": [{
          "fdcId": 2041543, "description": "PROTEIN BAR, CHOCOLATE CHIP COOKIE DOUGH", "dataType": "Branded",
          "brandOwner": "Quest Nutrition, LLC", "brandName": "QUEST",
          "servingSize": 60.0, "servingSizeUnit": "g", "householdServingFullText": "1 BAR",
          "foodNutrients": [
            {"nutrientId": 1003, "nutrientName": "Protein", "nutrientNumber": "203", "unitName": "G", "value": 35.0},
            {"nutrientId": 1004, "nutrientName": "Total lipid (fat)", "unitName": "G", "value": 13.3},
            {"nutrientId": 1005, "nutrientName": "Carbohydrate, by difference", "unitName": "G", "value": 36.7},
            {"nutrientId": 1008, "nutrientName": "Energy", "nutrientNumber": "208", "unitName": "KCAL", "value": 317}
          ]}]}
        """)
        let bar = try XCTUnwrap(result.first)
        XCTAssertEqual(bar.id, "usda:2041543")
        XCTAssertEqual(bar.source, "usda")
        XCTAssertEqual(bar.name, "Protein Bar, Chocolate Chip Cookie Dough")
        XCTAssertEqual(bar.brand, "Quest")
        XCTAssertEqual(bar.servingLabel, "1 bar (60 g)")
        XCTAssertEqual(bar.servingGrams, 60)
        XCTAssertEqual(bar.perServing.calories, 190.2, accuracy: 0.01)
        XCTAssertEqual(bar.perServing.protein, 21, accuracy: 0.01)
        XCTAssertEqual(FoodSearch.sourceName(bar), "USDA FoodData Central")
    }

    func testGenericFoodWithoutAServingIsPer100Grams() throws {
        let result = try foods("""
        {"foods": [{
          "fdcId": 171705, "description": "Bananas, raw", "dataType": "SR Legacy",
          "foodNutrients": [
            {"nutrientId": 1062, "unitName": "kJ", "value": 371},
            {"nutrientId": 2047, "unitName": "KCAL", "value": 89},
            {"nutrientId": 1003, "unitName": "G", "value": 1.09}
          ]}]}
        """)
        let banana = try XCTUnwrap(result.first)
        XCTAssertEqual(banana.name, "Bananas, raw")
        XCTAssertEqual(banana.servingLabel, "100 g")
        XCTAssertEqual(banana.servingGrams, 100)
        XCTAssertEqual(banana.perServing.calories, 89, accuracy: 0.01)
    }

    func testSurveyFoodUsesItsFoodMeasure() throws {
        let result = try foods("""
        {"foods": [{
          "fdcId": 2706087, "description": "Chicken, chicken roll, roasted", "dataType": "Survey (FNDDS)",
          "foodMeasures": [
            {"disseminationText": "1 slice", "gramWeight": 28},
            {"disseminationText": "Quantity not specified", "gramWeight": 85}
          ],
          "foodNutrients": [
            {"nutrientId": 1003, "unitName": "G", "value": 26.68},
            {"nutrientId": 1008, "unitName": "KCAL", "value": 164}
          ]}]}
        """)
        let chicken = try XCTUnwrap(result.first)
        XCTAssertEqual(chicken.name, "Chicken, chicken roll, roasted")
        XCTAssertEqual(chicken.servingLabel, "1 slice (28 g)")
        XCTAssertEqual(chicken.servingGrams, 28)
        XCTAssertEqual(chicken.perServing.calories, 45.92, accuracy: 0.01)
        XCTAssertEqual(chicken.perServing.protein, 7.47, accuracy: 0.01)
    }

    func testDrinksInMillilitresKeepTheGramsFieldOff() throws {
        let result = try foods("""
        {"foods": [{
          "fdcId": 1, "description": "ORANGE JUICE", "dataType": "Branded", "brandOwner": "Acme",
          "servingSize": 240, "servingSizeUnit": "MLT", "householdServingFullText": "1 cup",
          "foodNutrients": [{"nutrientId": 1008, "unitName": "KCAL", "value": 45}]}]}
        """)
        let juice = try XCTUnwrap(result.first)
        XCTAssertEqual(juice.servingLabel, "1 cup (240 ml)")
        XCTAssertNil(juice.servingGrams)
        XCTAssertEqual(juice.perServing.calories, 108, accuracy: 0.01)
    }

    func testFoodsWithoutCaloriesOrWithOddNutrientsAreHandled() throws {
        let result = try foods("""
        {"foods": [
          {"fdcId": 2, "description": "Water", "foodNutrients": []},
          {"fdcId": 3, "description": "Oats", "foodNutrients": [
            {"nutrientName": "No id"},
            {"nutrient": {"id": 1008, "unitName": "kcal"}, "amount": 379}
          ]}
        ]}
        """)
        XCTAssertEqual(result.map(\.name), ["Oats"])
        XCTAssertEqual(result.first?.perServing.calories ?? 0, 379, accuracy: 0.01)
    }

    func testEmptyResponse() throws {
        XCTAssertEqual(try foods(#"{"foods": []}"#), [])
        XCTAssertEqual(try foods(#"{"totalHits": 0}"#), [])
    }
}
