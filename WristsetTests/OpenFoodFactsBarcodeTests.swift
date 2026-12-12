import XCTest

final class OpenFoodFactsBarcodeTests: XCTestCase {
    func testProductResponseBecomesFoodUsingItsServing() throws {
        let food = try FoodSearch.openFoodFactsBarcodeFood(from: Data("""
        {
          "status": 1,
          "product": {
            "code": "0123456789012",
            "product_name": "Frozen Chicken Meal",
            "brands": "Example Foods",
            "serving_size": "1 meal (250 g)",
            "serving_quantity": 250,
            "nutriments": {
              "energy-kcal_100g": 200,
              "proteins_100g": 10,
              "carbohydrates_100g": 20,
              "fat_100g": 5
            }
          }
        }
        """.utf8))

        let result = try XCTUnwrap(food)
        XCTAssertEqual(result.id, "off:0123456789012")
        XCTAssertEqual(result.name, "Frozen Chicken Meal")
        XCTAssertEqual(result.brand, "Example Foods")
        XCTAssertEqual(result.servingLabel, "1 meal (250 g)")
        XCTAssertEqual(result.perServing.calories, 500, accuracy: 0.01)
        XCTAssertEqual(result.perServing.protein, 25, accuracy: 0.01)
        XCTAssertEqual(result.perServing.carbs, 50, accuracy: 0.01)
        XCTAssertEqual(result.perServing.fat, 12.5, accuracy: 0.01)
    }

    func testUnknownBarcodeResponseHasNoFood() throws {
        XCTAssertNil(try FoodSearch.openFoodFactsBarcodeFood(from: Data(#"{"status": 0}"#.utf8)))
    }

    func testProductWithoutNutritionCannotBeLoggedAsAnIdentifiedResult() throws {
        let food = try FoodSearch.openFoodFactsBarcodeFood(from: Data("""
        {"status": 1, "product": {"code": "0123456789012", "product_name": "Unknown meal"}}
        """.utf8))
        XCTAssertNil(food)
    }

    func testInvalidBarcodeIsRejectedBeforeNetworkLookup() async {
        do {
            _ = try await FoodSearch.searchBarcode("not-a-barcode")
            XCTFail("Expected invalid barcode to be rejected")
        } catch is FoodSearch.Failure {
        } catch {
            XCTFail("Unexpected error: \(error)")
        }
    }
}
