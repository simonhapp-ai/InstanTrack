import Foundation
import InstanTrackKit

nonisolated enum FoodLookupError: LocalizedError, Equatable {
    case invalidBarcode
    case notFound
    case rateLimited
    case offline
    case timeout
    case unavailable

    var errorDescription: String? {
        switch self {
        case .invalidBarcode: "Das sieht nicht nach einem gültigen Barcode aus."
        case .notFound: "Produkt nicht gefunden."
        case .rateLimited: "Gerade zu viele Anfragen. Bitte kurz warten."
        case .offline: "Du bist offline. Du kannst das Essen manuell eintragen."
        case .timeout: "Die Lebensmitteldatenbank hat nicht rechtzeitig geantwortet."
        case .unavailable: "Die Lebensmitteldatenbank ist gerade nicht erreichbar."
        }
    }
}

/// Result of a product lookup. Missing nutrients stay `nil` – never invented.
nonisolated struct FoodLookupResult: Hashable, Sendable {
    var barcode: String?
    var name: String
    var brand: String?
    var per100g: NutritionValues
    var servingSize: String?
    var imageURL: String?

    var hasIncompleteNutrition: Bool { !per100g.isComplete }
}

nonisolated protocol FoodLookupService: Sendable {
    func product(barcode: String) async throws -> FoodLookupResult
    func search(_ query: String) async throws -> [FoodLookupResult]
}

/// Direct Open Food Facts API access via URLSession (no SDK needed).
nonisolated struct OpenFoodFactsClient: FoodLookupService {
    let configuration: OpenFoodFactsConfiguration
    let session: URLSession

    static let fields = "code,product_name,product_name_de,product_name_en,brands,nutriments,serving_size,image_front_small_url"

    init(configuration: OpenFoodFactsConfiguration = .default, session: URLSession = .shared) {
        self.configuration = configuration
        self.session = session
    }

    func product(barcode: String) async throws -> FoodLookupResult {
        let code = barcode.trimmingCharacters(in: .whitespacesAndNewlines)
        guard BarcodeValidator.isValidGTIN(code) else { throw FoodLookupError.invalidBarcode }
        var components = URLComponents(url: configuration.baseURL.appendingPathComponent("product/\(code).json"),
                                       resolvingAgainstBaseURL: false)!
        components.queryItems = [URLQueryItem(name: "fields", value: Self.fields)]
        let data = try await get(components.url!)
        let response = try JSONDecoder().decode(ProductResponse.self, from: data)
        guard response.status == 1, let product = response.product, let result = product.result(barcode: code) else {
            throw FoodLookupError.notFound
        }
        return result
    }

    func search(_ query: String) async throws -> [FoodLookupResult] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count >= 2 else { return [] }
        var components = URLComponents(url: configuration.searchURL, resolvingAgainstBaseURL: false)!
        components.queryItems = [
            URLQueryItem(name: "q", value: String(trimmed.prefix(80))),
            URLQueryItem(name: "page_size", value: "20"),
            URLQueryItem(name: "langs", value: "de,en"),
            URLQueryItem(name: "fields", value: Self.fields),
        ]
        let data = try await get(components.url!)
        let response = try JSONDecoder().decode(SearchResponse.self, from: data)
        // Named products first, products with nutrition values before those without.
        return (response.hits ?? response.products ?? []).compactMap { $0.result(barcode: $0.code) }
            .sorted { ($0.per100g.calories != nil ? 0 : 1) < ($1.per100g.calories != nil ? 0 : 1) }
    }

    private func get(_ url: URL) async throws -> Data {
        var request = URLRequest(url: url, timeoutInterval: configuration.timeout)
        request.setValue(configuration.userAgent, forHTTPHeaderField: "User-Agent")
        request.setValue("application/json", forHTTPHeaderField: "Accept")

        var attempt = 0
        while true {
            do {
                let (data, response) = try await session.data(for: request)
                let status = (response as? HTTPURLResponse)?.statusCode ?? 0
                switch status {
                case 200..<300: return data
                case 404: throw FoodLookupError.notFound
                case 429: throw FoodLookupError.rateLimited
                case 500..<600:
                    if attempt < configuration.maxRetries {
                        attempt += 1
                        try await Task.sleep(for: .milliseconds(600 * attempt))
                        continue
                    }
                    throw FoodLookupError.unavailable
                default: throw FoodLookupError.unavailable
                }
            } catch let error as URLError {
                switch error.code {
                case .timedOut:
                    if attempt < configuration.maxRetries {
                        attempt += 1
                        continue
                    }
                    throw FoodLookupError.timeout
                case .notConnectedToInternet, .networkConnectionLost, .dataNotAllowed: throw FoodLookupError.offline
                default: throw FoodLookupError.unavailable
                }
            }
        }
    }

    // MARK: DTOs

    struct ProductResponse: Decodable {
        var status: Int?
        var product: OFFProduct?
    }

    /// `hits` (search-a-licious) or `products` (classic API).
    struct SearchResponse: Decodable {
        var hits: [OFFProduct]?
        var products: [OFFProduct]?
    }

    /// Brands come as "A, B" (product API) or ["xx:a", "b"] (search API).
    struct FlexibleBrands: Decodable {
        var values: [String]
        init(from decoder: Decoder) throws {
            let container = try decoder.singleValueContainer()
            if let list = try? container.decode([String].self) {
                values = list
            } else if let text = try? container.decode(String.self) {
                values = text.split(separator: ",").map(String.init)
            } else {
                values = []
            }
        }

        var first: String? {
            values.lazy.map { value -> String in
                let trimmed = value.trimmingCharacters(in: .whitespaces)
                let name = trimmed.hasPrefix("xx:") ? String(trimmed.dropFirst(3)) : trimmed
                return name.replacingOccurrences(of: "_", with: " ").replacingOccurrences(of: "-", with: " ")
            }
            .first { !$0.isEmpty }
        }
    }

    struct OFFProduct: Decodable {
        var code: String?
        var productName: String?
        var productNameDe: String?
        var productNameEn: String?
        var brands: FlexibleBrands?
        var nutriments: [String: FlexibleNumber]?
        var servingSize: String?
        var imageFrontSmallUrl: String?

        enum CodingKeys: String, CodingKey {
            case code, brands, nutriments
            case productName = "product_name"
            case productNameDe = "product_name_de"
            case productNameEn = "product_name_en"
            case servingSize = "serving_size"
            case imageFrontSmallUrl = "image_front_small_url"
        }

        func result(barcode: String?) -> FoodLookupResult? {
            let names = [productName, productNameDe, productNameEn].compactMap { $0?.trimmingCharacters(in: .whitespaces) }
            guard let name = names.first(where: { !$0.isEmpty }) else { return nil }
            let n = nutriments ?? [:]
            var calories = n["energy-kcal_100g"]?.value
            if calories == nil, let kilojoules = n["energy_100g"]?.value ?? n["energy-kj_100g"]?.value {
                // Unit conversion of provided data (kJ → kcal), not an estimate.
                calories = (kilojoules / 4.184 * 10).rounded() / 10
            }
            return FoodLookupResult(
                barcode: barcode,
                name: name,
                brand: brands?.first,
                per100g: NutritionValues(
                    calories: calories,
                    protein: n["proteins_100g"]?.value,
                    carbs: n["carbohydrates_100g"]?.value,
                    fat: n["fat_100g"]?.value
                ),
                servingSize: servingSize,
                imageURL: imageFrontSmallUrl
            )
        }
    }

    /// Open Food Facts sometimes sends numbers as strings.
    struct FlexibleNumber: Decodable {
        var value: Double?
        init(from decoder: Decoder) throws {
            let container = try decoder.singleValueContainer()
            if let number = try? container.decode(Double.self) {
                value = number.isFinite && number >= 0 ? number : nil
            } else if let text = try? container.decode(String.self) {
                value = Double(text.replacingOccurrences(of: ",", with: "."))
            } else {
                value = nil
            }
        }
    }
}
