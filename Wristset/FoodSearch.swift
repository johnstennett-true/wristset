import Foundation

/// Searches USDA FoodData Central first, then Open Food Facts when USDA has no API key, fails or finds nothing.
/// The rest of the app only sees `Food` values.
///
/// USDA needs a free api.data.gov key. It is read from the `USDAAPIKey` Info.plist entry, which the build fills
/// from the `USDA_API_KEY` build setting (see Config/Wristset.xcconfig). Builds without a key use Open Food Facts.
enum FoodSearch {
    struct Failure: LocalizedError {
        let errorDescription: String?
    }

    /// Foods matching `query`, best match first. Throws only when every source fails.
    static func search(_ query: String) async throws -> [Food] {
        if let key = usdaKey {
            do {
                let foods = try await USDA.search(query, key: key)
                if !foods.isEmpty { return foods }
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                // Fall through to Open Food Facts: offline, rate limited (HTTP 429) or a bad key.
            }
        }
        return try await OpenFoodFacts.search(query)
    }

    /// The name of the database a result came from, for section headers.
    static func sourceName(_ food: Food) -> String {
        food.source == USDA.source ? "USDA FoodData Central" : "Open Food Facts"
    }

    /// The key baked in at build time, or nil when the build had none.
    static var usdaKey: String? {
        guard let raw = Bundle.main.object(forInfoDictionaryKey: "USDAAPIKey") as? String else { return nil }
        let key = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        // An unexpanded "$(USDA_API_KEY)" means the build setting was missing.
        return key.isEmpty || key.hasPrefix("$(") ? nil : key
    }

    /// Foods from a FoodData Central search response. Internal so tests can feed it saved responses.
    static func usdaFoods(from data: Data) throws -> [Food] {
        try USDA.foods(from: data)
    }

    /// Looks up a scanned product barcode in Open Food Facts.
    static func searchBarcode(_ barcode: String) async throws -> Food? {
        try await OpenFoodFacts.food(barcode: barcode)
    }

    /// Decodes a saved Open Food Facts product response without making a network request.
    static func openFoodFactsBarcodeFood(from data: Data) throws -> Food? {
        try OpenFoodFacts.food(fromBarcodeResponse: data)
    }
}

/// USDA FoodData Central (fdc.nal.usda.gov): public domain (CC0). Branded foods carry the label's serving size;
/// their nutrients, like those of generic foods, are per 100 g (or 100 ml).
private enum USDA {
    static let source = "usda"
    private static let endpoint = "https://api.nal.usda.gov/fdc/v1/foods/search"
    private static let dataTypes = ["Branded", "Foundation", "SR Legacy", "Survey (FNDDS)"]

    private struct Request: Encodable {
        let query: String
        let dataType: [String]
        let pageSize: Int
    }

    private struct Response: Decodable {
        let foods: [Hit]?
    }

    private struct FoodMeasure: Decodable {
        let disseminationText: String?
        let gramWeight: Double
    }

    private struct Hit: Decodable {
        let fdcId: Int?
        let description: String?
        let dataType: String?
        let brandName: String?
        let brandOwner: String?
        let servingSize: Double?
        let servingSizeUnit: String?
        let householdServingFullText: String?
        let foodMeasures: [FoodMeasure]?
        let foodNutrients: [Nutrient]?

        private enum CodingKeys: String, CodingKey {
            case fdcId, description, dataType, brandName, brandOwner, servingSize, servingSizeUnit,
                 householdServingFullText, foodMeasures, foodNutrients
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            fdcId = try? c.decode(Int.self, forKey: .fdcId)
            description = try? c.decode(String.self, forKey: .description)
            dataType = try? c.decode(String.self, forKey: .dataType)
            brandName = try? c.decode(String.self, forKey: .brandName)
            brandOwner = try? c.decode(String.self, forKey: .brandOwner)
            servingSize = try? c.decode(Double.self, forKey: .servingSize)
            servingSizeUnit = try? c.decode(String.self, forKey: .servingSizeUnit)
            householdServingFullText = try? c.decode(String.self, forKey: .householdServingFullText)
            foodMeasures = try? c.decode([Lossy<FoodMeasure>].self, forKey: .foodMeasures).compactMap(\.value)
            // One odd nutrient shouldn't hide the food.
            foodNutrients = (try? c.decode([Lossy<Nutrient>].self, forKey: .foodNutrients))?.compactMap(\.value)
        }

        /// nil when the food has no usable name or calories.
        var food: Food? {
            guard let fdcId, let name = description?.trimmedOrNil, let n = foodNutrients else { return nil }
            func amount(_ ids: Int...) -> Double? {
                for id in ids { if let v = n.first(where: { $0.id == id && !$0.isKilojoules })?.value { return v } }
                return nil
            }
            // Energy: kcal (1008), else the Atwater kcal values generic foods use, else kJ.
            guard let kcal = amount(1008, 2048, 2047)
                    ?? n.first(where: { [1008, 1062].contains($0.id) && $0.isKilojoules })?.value.map({ $0 / 4.184 })
            else { return nil }
            let per100 = Nutrients(calories: kcal, protein: amount(1003) ?? 0,
                                   carbs: amount(1005) ?? 0, fat: amount(1004) ?? 0)

            let unit = servingSizeUnit?.lowercased() ?? ""
            let isGrams = ["g", "grm", "gm", "gram", "grams"].contains(unit)
            let isMillilitres = ["ml", "mlt", "milliliter", "millilitre"].contains(unit)
            let size = (servingSize ?? 0) > 0 ? servingSize : nil

            let label: String
            let perServing: Nutrients
            let grams: Double?
            if let size, isGrams || isMillilitres {
                let amountText = "\(size.formatted(.number.precision(.fractionLength(0...1)).grouping(.never))) \(isGrams ? "g" : "ml")"
                if let household = householdServingFullText?.trimmedOrNil.map(Self.lowercasedIfShouting), !household.isPlainWeight {
                    label = "\(household) (\(amountText))"
                } else {
                    label = amountText
                }
                perServing = per100 * (size / 100)
                // Millilitres aren't grams, so the Grams field stays off for drinks.
                grams = isGrams ? size : nil
            } else if let measure = foodMeasures?.first(where: { $0.gramWeight > 0 }) {
                let amountText = "\(measure.gramWeight.formatted(.number.precision(.fractionLength(0...1)).grouping(.never))) g"
                label = measure.disseminationText?.trimmedOrNil.map { "\($0) (\(amountText))" } ?? amountText
                perServing = per100 * (measure.gramWeight / 100)
                grams = measure.gramWeight
            } else {
                label = "100 g"
                perServing = per100
                grams = 100
            }

            let brand = (brandName?.trimmedOrNil ?? brandOwner?.trimmedOrNil).map(Self.tidy) ?? ""
            return Food(id: "\(USDA.source):\(fdcId)", name: Self.tidy(name), brand: brand, servingLabel: label,
                        perServing: perServing, source: USDA.source, servingGrams: grams)
        }

        /// "1 BAR" becomes "1 bar"; mixed case is kept.
        static func lowercasedIfShouting(_ text: String) -> String {
            text == text.uppercased() ? text.lowercased() : text
        }

        /// Branded names arrive in capitals ("QUEST, PROTEIN BAR"); make those readable. Mixed case is kept.
        static func tidy(_ text: String) -> String {
            text == text.uppercased() ? text.lowercased().capitalized : text
        }
    }

    /// One nutrient of a search result. Accepts the flat search shape (nutrientId, value, unitName) and the
    /// nested shape of full food records (nutrient { id, unitName }, amount).
    private struct Nutrient: Decodable {
        let id: Int
        let value: Double?
        let unit: String

        var isKilojoules: Bool { unit.lowercased() == "kj" }

        private struct Inner: Decodable {
            let id: Int?
            let unitName: String?
        }

        private enum CodingKeys: String, CodingKey {
            case nutrientId, value, unitName, nutrient, amount
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            let inner = try? c.decode(Inner.self, forKey: .nutrient)
            guard let id = (try? c.decode(Int.self, forKey: .nutrientId)) ?? inner?.id else {
                throw DecodingError.dataCorruptedError(forKey: .nutrientId, in: c, debugDescription: "No nutrient id")
            }
            self.id = id
            value = (try? c.decode(Double.self, forKey: .value)) ?? (try? c.decode(Double.self, forKey: .amount))
            unit = (try? c.decode(String.self, forKey: .unitName)) ?? inner?.unitName ?? ""
        }
    }

    /// Decodes a value, or nil instead of failing the whole list.
    private struct Lossy<T: Decodable>: Decodable {
        let value: T?
        init(from decoder: Decoder) throws { value = try? T(from: decoder) }
    }

    static func foods(from data: Data) throws -> [Food] {
        let hits = try JSONDecoder().decode(Response.self, from: data).foods ?? []
        var seen = Set<String>()
        return hits.compactMap(\.food).filter { seen.insert($0.id).inserted }
    }

    static func search(_ query: String, key: String) async throws -> [Food] {
        var request = URLRequest(url: URL(string: endpoint)!, timeoutInterval: 15)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        // In a header rather than the URL, so the key stays out of logged addresses.
        request.setValue(key, forHTTPHeaderField: "X-Api-Key")
        request.httpBody = try JSONEncoder().encode(Request(query: query, dataType: dataTypes, pageSize: 30))
        let (data, response) = try await URLSession.shared.data(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else {
            throw FoodSearch.Failure(errorDescription: "USDA FoodData Central is unavailable right now.")
        }
        return try foods(from: data)
    }
}

/// Open Food Facts (openfoodfacts.org): a free, open food database (ODbL) that needs no account or API key.
private enum OpenFoodFacts {
    private static let endpoint = "https://search.openfoodfacts.org/search"
    private static let productEndpoint = "https://world.openfoodfacts.org/api/v2/product"
    private static let fields = "code,product_name,product_name_en,brands,serving_size,serving_quantity,nutriments"

    private struct Response: Decodable {
        let hits: [Hit]
    }

    private struct ProductResponse: Decodable {
        let status: Int?
        let product: Hit?
    }

    private struct Hit: Decodable {
        let code: String?
        let product_name: String?
        let product_name_en: String?
        let brands: [String]?
        let serving_size: String?
        let serving_quantity: Double?
        let nutriments: [String: Double]?

        private enum CodingKeys: String, CodingKey {
            case code, product_name, product_name_en, brands, serving_size, serving_quantity, nutriments
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            code = try? c.decode(String.self, forKey: .code)
            product_name = try? c.decode(String.self, forKey: .product_name)
            product_name_en = try? c.decode(String.self, forKey: .product_name_en)
            brands = (try? c.decode([String].self, forKey: .brands))
                ?? (try? c.decode(String.self, forKey: .brands))?.split(separator: ",").map(String.init)
            serving_size = try? c.decode(String.self, forKey: .serving_size)
            // Some products store these as strings or leave them out.
            serving_quantity = (try? c.decode(Double.self, forKey: .serving_quantity))
                ?? (try? c.decode(String.self, forKey: .serving_quantity)).flatMap(Double.init)
            // Keep the numbers and drop anything else, such as unit strings, without losing the rest.
            nutriments = (try? c.decode([String: LossyNumber].self, forKey: .nutriments))?.compactMapValues(\.value)
        }

        /// nil when the product has no usable name or calories.
        var food: Food? {
            let name = (product_name?.trimmedOrNil ?? product_name_en?.trimmedOrNil)
            guard let name, let code, let n = nutriments else { return nil }
            let per100: Nutrients
            if let kcal = n["energy-kcal_100g"] ?? n["energy_100g"].map({ $0 / 4.184 }) {
                per100 = Nutrients(calories: kcal, protein: n["proteins_100g"] ?? 0,
                                   carbs: n["carbohydrates_100g"] ?? 0, fat: n["fat_100g"] ?? 0)
            } else {
                return nil
            }
            // The serving weight, from its own field or else from text like "1 bar (40 g)". 100 g only when neither has it.
            let grams = (serving_quantity ?? 0) > 0 ? serving_quantity : serving_size.flatMap(Food.grams(in:))
            let label = grams.map { g in serving_size?.trimmedOrNil ?? "\(g.formatted(.number.grouping(.never))) g" } ?? "100 g"
            let brand = brands?.first.map { $0.replacingOccurrences(of: #"^[a-z]{2}:"#, with: "",
                                                                     options: .regularExpression) } ?? ""
            return Food(id: "off:\(code)", name: name, brand: brand.replacingOccurrences(of: "-", with: " ").capitalized,
                        servingLabel: label, perServing: per100 * ((grams ?? 100) / 100), source: "off",
                        servingGrams: grams ?? 100)
        }
    }

    /// A number that may arrive as a number or as text; anything else becomes nil instead of failing.
    private struct LossyNumber: Decodable {
        let value: Double?

        init(from decoder: Decoder) throws {
            let c = try decoder.singleValueContainer()
            value = (try? c.decode(Double.self)) ?? (try? c.decode(String.self)).flatMap(Double.init)
        }
    }

    /// Foods matching `query`, best match first. Throws when offline or the service is unavailable.
    static func search(_ query: String) async throws -> [Food] {
        var components = URLComponents(string: endpoint)!
        components.queryItems = [
            URLQueryItem(name: "q", value: query),
            URLQueryItem(name: "page_size", value: "30"),
            URLQueryItem(name: "fields", value: fields),
        ]
        var request = URLRequest(url: components.url!, timeoutInterval: 15)
        // Open Food Facts asks apps to identify themselves.
        request.setValue("Wristset/1.0 (open source iOS app)", forHTTPHeaderField: "User-Agent")
        let (data, response) = try await URLSession.shared.data(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else {
            throw FoodSearch.Failure(errorDescription: "The food database is unavailable right now. Try again in a moment.")
        }
        let hits = try JSONDecoder().decode(Response.self, from: data).hits
        var seen = Set<String>()
        return hits.compactMap(\.food).filter { seen.insert($0.id).inserted }
    }

    static func food(barcode: String) async throws -> Food? {
        guard (8...14).contains(barcode.count),
              barcode.utf8.allSatisfy({ (48...57).contains($0) }) else {
            throw FoodSearch.Failure(errorDescription: "This barcode format isn't supported. Search for the food by name instead.")
        }

        var components = URLComponents(string: "\(productEndpoint)/\(barcode).json")!
        components.queryItems = [URLQueryItem(name: "fields", value: fields)]
        var request = URLRequest(url: components.url!, timeoutInterval: 15)
        request.setValue("Wristset/1.0 (open source iOS app)", forHTTPHeaderField: "User-Agent")
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let status = (response as? HTTPURLResponse)?.statusCode else {
            throw FoodSearch.Failure(errorDescription: "The food database is unavailable right now. Try again in a moment.")
        }
        if status == 404 { return nil }
        guard status == 200 else {
            throw FoodSearch.Failure(errorDescription: "The food database is unavailable right now. Try again in a moment.")
        }
        return try food(fromBarcodeResponse: data)
    }

    static func food(fromBarcodeResponse data: Data) throws -> Food? {
        let response = try JSONDecoder().decode(ProductResponse.self, from: data)
        guard response.status == 1 else { return nil }
        return response.product?.food
    }
}

private extension String {
    var trimmedOrNil: String? {
        let t = trimmingCharacters(in: .whitespacesAndNewlines)
        return t.isEmpty ? nil : t
    }
}
