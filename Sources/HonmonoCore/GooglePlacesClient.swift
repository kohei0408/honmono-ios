import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Google Places API (New) — text search + place details incl. reviews.
/// Docs: https://developers.google.com/maps/documentation/places/web-service/text-search
public struct GooglePlacesClient: Sendable {
    public let apiKey: String
    public let http: HTTPClient
    public var baseURL = URL(string: "https://places.googleapis.com/v1")!

    public init(apiKey: String, http: HTTPClient = URLSessionHTTPClient()) {
        self.apiKey = apiKey; self.http = http
    }

    static let searchFields = [
        "places.id", "places.displayName", "places.formattedAddress", "places.location", "places.rating",
        "places.userRatingCount", "places.priceLevel", "places.priceRange", "places.websiteUri",
        "places.googleMapsUri", "places.primaryType", "places.photos"
    ].joined(separator: ",")

    static let detailFields = [
        "id", "displayName", "formattedAddress", "location", "rating", "userRatingCount", "priceLevel",
        "priceRange", "websiteUri", "googleMapsUri", "primaryType", "photos", "reviews", "editorialSummary"
    ].joined(separator: ",")

    public struct Coordinate: Sendable { public var latitude: Double; public var longitude: Double
        public init(latitude: Double, longitude: Double) { self.latitude = latitude; self.longitude = longitude } }

    public func searchRestaurants(query: String, near coordinate: Coordinate? = nil, languageCode: String = "en") async throws -> [Restaurant] {
        guard !apiKey.isEmpty else { throw HonmonoError.missingAPIKey("Google Places") }
        var request = URLRequest(url: URL(string: baseURL.absoluteString + "/places:searchText")!)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(apiKey, forHTTPHeaderField: "X-Goog-Api-Key")
        request.setValue(Self.searchFields, forHTTPHeaderField: "X-Goog-FieldMask")

        var body: [String: Any] = [
            "textQuery": query,
            "includedType": "restaurant",
            "languageCode": languageCode,
            "regionCode": "JP",
            "pageSize": 20
        ]
        if let coordinate {
            body["locationBias"] = ["circle": [
                "center": ["latitude": coordinate.latitude, "longitude": coordinate.longitude],
                "radius": 3000.0
            ]]
        }
        request.httpBody = try JSONSerialization.data(withJSONObject: body)

        let (data, _) = try await http.send(request)
        do {
            let decoded = try JSONDecoder().decode(SearchResponse.self, from: data)
            return (decoded.places ?? []).map { $0.toRestaurant() }
        } catch {
            throw HonmonoError.decoding(String(describing: error))
        }
    }

    public func details(placeID: String, languageCode: String = "en") async throws -> PlaceDetails {
        guard !apiKey.isEmpty else { throw HonmonoError.missingAPIKey("Google Places") }
        var components = URLComponents(url: baseURL.appendingPathComponent("places/\(placeID)"), resolvingAgainstBaseURL: false)!
        components.queryItems = [URLQueryItem(name: "languageCode", value: languageCode)]
        var request = URLRequest(url: components.url!)
        request.setValue(apiKey, forHTTPHeaderField: "X-Goog-Api-Key")
        request.setValue(Self.detailFields, forHTTPHeaderField: "X-Goog-FieldMask")

        let (data, _) = try await http.send(request)
        do {
            let place = try JSONDecoder().decode(Place.self, from: data)
            return PlaceDetails(restaurant: place.toRestaurant(),
                                reviews: (place.reviews ?? []).compactMap { $0.toReview() },
                                editorialSummary: place.editorialSummary?.text)
        } catch {
            throw HonmonoError.decoding(String(describing: error))
        }
    }

    /// URL for a place photo (the API key is included, so do not log this URL).
    public func photoURL(photoName: String, maxWidth: Int = 800) -> URL? {
        var components = URLComponents(string: "https://places.googleapis.com/v1/\(photoName)/media")
        components?.queryItems = [URLQueryItem(name: "maxWidthPx", value: String(maxWidth)),
                                  URLQueryItem(name: "key", value: apiKey)]
        return components?.url
    }

    // MARK: - Wire format

    struct SearchResponse: Decodable { let places: [Place]? }

    struct LocalizedText: Decodable { let text: String?; let languageCode: String? }
    struct LatLng: Decodable { let latitude: Double?; let longitude: Double? }
    struct Money: Decodable { let currencyCode: String?; let units: String? }
    struct PriceRange: Decodable { let startPrice: Money?; let endPrice: Money? }
    struct Photo: Decodable { let name: String? }
    struct PlaceReview: Decodable {
        let rating: Double?
        let text: LocalizedText?
        let originalText: LocalizedText?
        let relativePublishTimeDescription: String?

        func toReview() -> Review? {
            guard let rating else { return nil }
            let body = text?.text ?? originalText?.text ?? ""
            let language = originalText?.languageCode ?? text?.languageCode
            return Review(rating: rating, text: body, languageCode: language, relativeTime: relativePublishTimeDescription)
        }
    }

    struct Place: Decodable {
        let id: String
        let displayName: LocalizedText?
        let formattedAddress: String?
        let location: LatLng?
        let rating: Double?
        let userRatingCount: Int?
        let priceLevel: String?
        let priceRange: PriceRange?
        let websiteUri: String?
        let googleMapsUri: String?
        let primaryType: String?
        let photos: [Photo]?
        let reviews: [PlaceReview]?
        let editorialSummary: LocalizedText?

        func toRestaurant() -> Restaurant {
            Restaurant(
                id: id,
                name: displayName?.text ?? "Unknown",
                address: formattedAddress,
                latitude: location?.latitude,
                longitude: location?.longitude,
                rating: rating,
                userRatingCount: userRatingCount,
                priceLevel: priceLevel.flatMap(PriceLevel.init(rawValue:)),
                priceRangeText: Self.format(priceRange),
                websiteURL: websiteUri.flatMap(URL.init(string:)),
                googleMapsURL: googleMapsUri.flatMap(URL.init(string:)),
                primaryType: primaryType,
                photoName: photos?.first?.name
            )
        }

        static func format(_ range: PriceRange?) -> String? {
            guard let range else { return nil }
            func yen(_ money: Money?) -> String? {
                guard let units = money?.units, let value = Int(units) else { return nil }
                let formatter = NumberFormatter()
                formatter.numberStyle = .decimal
                formatter.groupingSeparator = ","
                return "¥" + (formatter.string(from: NSNumber(value: value)) ?? units)
            }
            switch (yen(range.startPrice), yen(range.endPrice)) {
            case let (start?, end?): return "\(start)–\(end)"
            case let (start?, nil): return "\(start)+"
            case let (nil, end?): return "up to \(end)"
            default: return nil
            }
        }
    }
}
