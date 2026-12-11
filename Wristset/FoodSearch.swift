import Foundation

/// Searches Open Food Facts (openfoodfacts.org): a free, open food database (ODbL) that needs no account
/// or API key. To use another source, such as USDA FoodData Central, replace this file; the rest of the
/// app only sees `Food` values.
enum FoodSearch {
    struct Failure: LocalizedError {
        let errorDescription: String?
    }

    private static let endpoint = "https://search.openfoodfacts.org/search"
    private static let fields = "code,product_name,product_name_en,brands,serving_size,serving_quantity,nutriments"

    private struct Response: Decodable {
        let hits: [Hit]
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
            brands = try? c.decode([String].self, forKey: .brands)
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
            throw Failure(errorDescription: "The food database is unavailable right now. Try again in a moment.")
        }
        let hits = try JSONDecoder().decode(Response.self, from: data).hits
        var seen = Set<String>()
        return hits.compactMap(\.food).filter { seen.insert($0.id).inserted }
    }
}

private extension String {
    var trimmedOrNil: String? {
        let t = trimmingCharacters(in: .whitespacesAndNewlines)
        return t.isEmpty ? nil : t
    }
}
