import Foundation

/// Looks up a scanned barcode against the free Open Food Facts database to turn
/// a numeric product code into a human-readable name to add to the pantry.
struct OpenFoodFacts {
    enum LookupError: LocalizedError {
        case notFound
        case network(String)

        var errorDescription: String? {
            switch self {
            case .notFound: return "No product found for that barcode."
            case .network(let message): return message
            }
        }
    }

    private struct Response: Decodable {
        let status: Int
        let product: Product?

        struct Product: Decodable {
            let productName: String?
            let brands: String?

            enum CodingKeys: String, CodingKey {
                case productName = "product_name"
                case brands
            }
        }
    }

    var session: URLSession = .shared

    /// Returns a display name for the given barcode, or throws if nothing matches.
    func productName(for barcode: String) async throws -> String {
        let trimmed = barcode.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty,
              let url = URL(string: "https://world.openfoodfacts.org/api/v2/product/\(trimmed).json?fields=product_name,brands") else {
            throw LookupError.notFound
        }

        var request = URLRequest(url: url)
        // Open Food Facts asks clients to identify themselves via User-Agent.
        request.setValue("FoodTrend/1.0 (iOS)", forHTTPHeaderField: "User-Agent")

        do {
            let (data, response) = try await session.data(for: request)
            if let http = response as? HTTPURLResponse, http.statusCode == 404 {
                throw LookupError.notFound
            }
            let decoded = try JSONDecoder().decode(Response.self, from: data)
            guard decoded.status == 1, let product = decoded.product else {
                throw LookupError.notFound
            }
            let name = product.productName?.trimmingCharacters(in: .whitespaces)
            guard let name, !name.isEmpty else {
                throw LookupError.notFound
            }
            return name
        } catch let error as LookupError {
            throw error
        } catch {
            throw LookupError.network(error.localizedDescription)
        }
    }
}
