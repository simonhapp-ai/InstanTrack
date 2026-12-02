import XCTest
@testable import InstanTrack

/// The new Open Food Facts search ("search-a-licious") answers with `hits` and brand lists.
final class FoodSearchDecodingTests: XCTestCase {
    func testSearchHitsDecodeWithBrandListsAndMissingValues() throws {
        let json = """
        {"hits":[
          {"code":"7613100171759","product_name":"Magerquark","brands":["xx:schwarzwaldmilch"]},
          {"code":"4061458014151","product_name":"Skyr natur","brands":["xx:Aldi_bio","xx:bio"],
           "nutriments":{"energy-kcal_100g":63,"proteins_100g":"11,0","carbohydrates_100g":4,"fat_100g":0.2}},
          {"code":"1","brands":["x"]}
        ],"count":3}
        """
        let response = try JSONDecoder().decode(OpenFoodFactsClient.SearchResponse.self, from: Data(json.utf8))
        let results = (response.hits ?? []).compactMap { $0.result(barcode: $0.code) }
        XCTAssertEqual(results.count, 2, "hits without a name are skipped")
        XCTAssertEqual(results[0].brand, "schwarzwaldmilch")
        XCTAssertNil(results[0].per100g.calories, "unknown stays unknown – loaded by barcode on tap")
        XCTAssertEqual(results[1].brand, "Aldi bio")
        XCTAssertEqual(results[1].per100g.protein, 11)
    }

    func testClassicProductResponseStillDecodes() throws {
        let json = """
        {"status":1,"product":{"code":"4014500513133","product_name":"Haferflocken","brands":"Kölln, Peter Kölln",
         "nutriments":{"energy_100g":1569,"proteins_100g":13.5,"carbohydrates_100g":58.7,"fat_100g":7}}}
        """
        let response = try JSONDecoder().decode(OpenFoodFactsClient.ProductResponse.self, from: Data(json.utf8))
        let result = try XCTUnwrap(response.product?.result(barcode: "4014500513133"))
        XCTAssertEqual(result.brand, "Kölln")
        XCTAssertEqual(result.per100g.calories ?? 0, 375, accuracy: 0.5, "kJ → kcal conversion of provided data")
    }
}
