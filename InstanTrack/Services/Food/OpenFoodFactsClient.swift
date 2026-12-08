import Foundation
import InstanTrackKit

nonisolated enum FoodLookupError: LocalizedError, Equatable {
    case invalidBarcode, notFound, rateLimited, offline, timeout, unavailable

    var errorDescription: String? {
        switch self {
        case .invalidBarcode: "Das sieht nicht nach einem gültigen Barcode aus."
        case .notFound: "Produkt nicht gefunden. Such es oder sprich es ein."
        case .rateLimited: "Gerade zu viele Anfragen. Bitte kurz warten."
        case .offline: "Du bist offline. Die Bibliothek auf dem Gerät funktioniert trotzdem."
        case .timeout: "Die Produktdatenbank hat nicht rechtzeitig geantwortet."
        case .unavailable: "Die Produktdatenbank ist gerade nicht erreichbar."
        }
    }
}

nonisolated protocol ProductLookup: Sendable {
    func product(barcode: String) async throws -> FoodItem
    func search(_ query: String) async throws -> [FoodItem]
}

/// Open Food Facts (free, open data, ODbL) via URLSession. Missing values stay `nil`.
nonisolated struct OpenFoodFactsClient: ProductLookup {
    var session: URLSession = .shared
    var userAgent = "InstanTrack/0.1 (iOS)"
    var timeout: TimeInterval = 8

    static let fields = "code,product_name,product_name_de,brands,nutriments,serving_quantity,image_front_small_url,categories_tags"

    func product(barcode: String) async throws -> FoodItem {
        let code = barcode.trimmingCharacters(in: .whitespacesAndNewlines)
        guard BarcodeValidator.isValidGTIN(code) else { throw FoodLookupError.invalidBarcode }
        var components = URLComponents(string: "https://world.openfoodfacts.org/api/v2/product/\(code).json")!
        components.queryItems = [URLQueryItem(name: "fields", value: Self.fields)]
        let data = try await get(components.url!)
        let response = try JSONDecoder().decode(ProductResponse.self, from: data)
        guard response.status == 1, let item = response.product?.item(barcode: code) else { throw FoodLookupError.notFound }
        return item
    }

    func search(_ query: String) async throws -> [FoodItem] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count >= 3 else { return [] }
        var components = URLComponents(string: "https://search.openfoodfacts.org/search")!
        components.queryItems = [
            URLQueryItem(name: "q", value: String(trimmed.prefix(80))),
            URLQueryItem(name: "page_size", value: "20"),
            URLQueryItem(name: "langs", value: "de,en"),
            URLQueryItem(name: "fields", value: Self.fields),
        ]
        let data = try await get(components.url!)
        let response = try JSONDecoder().decode(SearchResponse.self, from: data)
        return (response.hits ?? response.products ?? []).compactMap { $0.item(barcode: $0.code) }
            .filter { $0.per100.kcal != nil }
    }

    private func get(_ url: URL) async throws -> Data {
        var request = URLRequest(url: url, timeoutInterval: timeout)
        request.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        do {
            let (data, response) = try await session.data(for: request)
            switch (response as? HTTPURLResponse)?.statusCode ?? 0 {
            case 200..<300: return data
            case 404: throw FoodLookupError.notFound
            case 429: throw FoodLookupError.rateLimited
            default: throw FoodLookupError.unavailable
            }
        } catch let error as URLError {
            switch error.code {
            case .timedOut: throw FoodLookupError.timeout
            case .notConnectedToInternet, .networkConnectionLost, .dataNotAllowed: throw FoodLookupError.offline
            default: throw FoodLookupError.unavailable
            }
        }
    }

    struct ProductResponse: Decodable {
        var status: Int?
        var product: OFFProduct?
    }

    struct SearchResponse: Decodable {
        var hits: [OFFProduct]?
        var products: [OFFProduct]?
    }

    struct FlexibleBrands: Decodable {
        var first: String?
        init(from decoder: Decoder) throws {
            let container = try decoder.singleValueContainer()
            let values = (try? container.decode([String].self)) ?? ((try? container.decode(String.self))?.split(separator: ",").map(String.init) ?? [])
            first = values.lazy.map { $0.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: "xx:", with: "") }.first { !$0.isEmpty }
        }
    }

    struct FlexibleNumber: Decodable {
        var value: Double?
        init(from decoder: Decoder) throws {
            let container = try decoder.singleValueContainer()
            if let number = try? container.decode(Double.self) { value = number.isFinite && number >= 0 ? number : nil }
            else if let text = try? container.decode(String.self) { value = Double(text.replacingOccurrences(of: ",", with: ".")) }
        }
    }

    /// OFF stores micronutrients in grams per 100 g.
    static let microKeys: [(String, Micronutrient)] = [
        ("fiber", .fiber), ("vitamin-a", .vitaminA), ("vitamin-c", .vitaminC), ("vitamin-d", .vitaminD), ("vitamin-e", .vitaminE),
        ("vitamin-k", .vitaminK), ("vitamin-b1", .vitaminB1), ("vitamin-b2", .vitaminB2), ("vitamin-pp", .niacin),
        ("vitamin-b6", .vitaminB6), ("vitamin-b9", .folate), ("vitamin-b12", .vitaminB12), ("potassium", .potassium),
        ("calcium", .calcium), ("magnesium", .magnesium), ("iron", .iron), ("zinc", .zinc), ("phosphorus", .phosphorus),
        ("selenium", .selenium), ("iodine", .iodine),
    ]

    struct OFFProduct: Decodable {
        var code: String?
        var productName: String?
        var productNameDe: String?
        var brands: FlexibleBrands?
        var nutriments: [String: FlexibleNumber]?
        var servingQuantity: FlexibleNumber?
        var imageFrontSmallUrl: String?
        var categoriesTags: [String]?

        enum CodingKeys: String, CodingKey {
            case code, brands, nutriments
            case productName = "product_name"
            case productNameDe = "product_name_de"
            case servingQuantity = "serving_quantity"
            case imageFrontSmallUrl = "image_front_small_url"
            case categoriesTags = "categories_tags"
        }

        func item(barcode: String?) -> FoodItem? {
            guard let name = [productNameDe, productName].compactMap({ $0?.trimmingCharacters(in: .whitespaces) }).first(where: { !$0.isEmpty }) else {
                return nil
            }
            let n = nutriments ?? [:]
            var kcal = n["energy-kcal_100g"]?.value
            if kcal == nil, let kj = n["energy-kj_100g"]?.value ?? n["energy_100g"]?.value { kcal = (kj / 4.184).rounded() }
            var micros: [Micronutrient: Double] = [:]
            for (key, nutrient) in OpenFoodFactsClient.microKeys {
                guard let grams = n["\(key)_100g"]?.value, grams > 0 else { continue }
                switch nutrient.unit {
                case .gram: micros[nutrient] = grams
                case .milligram: micros[nutrient] = grams * 1000
                case .microgram: micros[nutrient] = grams * 1_000_000
                }
            }
            let isDrink = (categoriesTags ?? []).contains { $0.contains("beverages") || $0.contains("getranke") }
            var portions: [Portion] = []
            if let serving = servingQuantity?.value, serving > 0 { portions.append(Portion(name: "Portion", amount: serving)) }
            return FoodItem(id: "off:\(barcode ?? UUID().uuidString)", name: name, brand: brands?.first, barcode: barcode,
                            emoji: isDrink ? "🥤" : "🛒", category: isDrink ? .drink : .snack, unit: isDrink ? .milliliter : .gram,
                            per100: Nutrients(kcal: kcal, protein: n["proteins_100g"]?.value, carbs: n["carbohydrates_100g"]?.value,
                                              fat: n["fat_100g"]?.value, sugar: n["sugars_100g"]?.value,
                                              saturatedFat: n["saturated-fat_100g"]?.value, salt: n["salt_100g"]?.value, micros: micros),
                            portions: portions, source: .openFoodFacts, imageURL: imageFrontSmallUrl)
        }
    }
}
