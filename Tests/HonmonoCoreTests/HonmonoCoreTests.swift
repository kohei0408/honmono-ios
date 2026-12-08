import XCTest
@testable import HonmonoCore
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Returns canned responses by URL substring.
struct MockHTTPClient: HTTPClient {
    let routes: [(match: String, body: String)]

    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let url = request.url!.absoluteString
        guard let route = routes.first(where: { url.contains($0.match) }) else {
            throw HonmonoError.http(status: 404, body: url)
        }
        let response = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
        return (Data(route.body.utf8), response)
    }
}

enum Fixtures {
    static let placeDetails = """
    {
      "id": "abc123",
      "displayName": {"text": "Menya Test", "languageCode": "en"},
      "formattedAddress": "1-2-3 Jinnan, Shibuya, Tokyo 150-0041, Japan",
      "location": {"latitude": 35.66, "longitude": 139.70},
      "rating": 4.4,
      "userRatingCount": 1200,
      "priceLevel": "PRICE_LEVEL_INEXPENSIVE",
      "priceRange": {"startPrice": {"currencyCode": "JPY", "units": "1000"}, "endPrice": {"currencyCode": "JPY", "units": "2000"}},
      "websiteUri": "https://example.jp",
      "googleMapsUri": "https://maps.google.com/?cid=1",
      "primaryType": "ramen_restaurant",
      "photos": [{"name": "places/abc123/photos/p1"}],
      "reviews": [
        {"rating": 5, "text": {"text": "Amazing broth", "languageCode": "en"}, "originalText": {"text": "スープが最高", "languageCode": "ja"}},
        {"rating": 4, "text": {"text": "Good", "languageCode": "en"}, "originalText": {"text": "Good", "languageCode": "en"}},
        {"rating": 5, "text": {"text": "Best ramen", "languageCode": "en"}, "originalText": {"text": "最高のラーメン", "languageCode": "ja"}}
      ]
    }
    """

    static let youtubeSearch = """
    {"items": [
      {"id": {"videoId": "v1"}, "snippet": {"title": "渋谷の絶品ラーメン", "channelTitle": "グルメch", "publishedAt": "2025-01-01T00:00:00Z"}},
      {"id": {"videoId": "v2"}, "snippet": {"title": "Best ramen in Tokyo &amp; more", "channelTitle": "Foodie", "publishedAt": "2025-02-01T00:00:00Z"}}
    ]}
    """

    static let youtubeStats = """
    {"items": [{"id": "v1", "statistics": {"viewCount": "120000"}}, {"id": "v2", "statistics": {"viewCount": "5000"}}]}
    """

    static let findingsJSON = """
    {
      "japanesePopularityScore": 85, "japanesePopularityReason": "Long queues of office workers",
      "tabelogRating": "3.72", "tabelogReviewCount": 950,
      "reviewSentimentScore": 88, "reviewSentimentReason": "Consistently praised",
      "priceFairnessScore": 90, "priceFairnessReason": "Under ¥1,500 for a bowl", "typicalSpendPerPersonJPY": 1200,
      "menuQualityScore": 86, "menuQualityReason": "House-made noodles", "signatureDishes": ["Tonkotsu ramen"],
      "touristTrapRisk": 10, "touristTrapReason": "",
      "tipsForVisitors": ["Go before 11:30"],
      "evidence": [{"platform": "tabelog", "summary": "3.72 on Tabelog", "url": "https://tabelog.com/x"},
                   {"platform": "Instagram", "summary": "Many Japanese posts", "url": ""}]
    }
    """

    static var claudeResponse: String {
        let escaped = String(data: try! JSONSerialization.data(withJSONObject: ["Here is my research:\n" + findingsJSON], options: [.fragmentsAllowed]), encoding: .utf8)!
        // escaped is a JSON array with one string: ["..."] -> take the inner string literal
        let inner = String(escaped.dropFirst().dropLast())
        return """
        {"content": [
          {"type": "server_tool_use", "id": "s1", "name": "web_search", "input": {"query": "Menya Test tabelog"}},
          {"type": "text", "text": \(inner), "citations": [{"type": "web_search_result_location", "url": "https://www.instagram.com/p/xyz", "title": "IG"}]}
        ], "stop_reason": "end_turn"}
        """
    }
}

final class ScoringEngineTests: XCTestCase {
    func testTabelogMapping() {
        XCTAssertEqual(ScoringEngine.tabelogToScore(3.5), 70, accuracy: 0.001)
        XCTAssertEqual(ScoringEngine.tabelogToScore(3.65), 80, accuracy: 0.001)
        XCTAssertEqual(ScoringEngine.tabelogToScore(4.5), 100)
        XCTAssertEqual(ScoringEngine.tabelogToScore(0.5), 0)
    }

    func testBayesianRatingShrinksSmallSamples() {
        let few = ScoringEngine.bayesianRating(rating: 5.0, count: 3)
        let many = ScoringEngine.bayesianRating(rating: 5.0, count: 3000)
        XCTAssertLessThan(few, 4.1)
        XCTAssertGreaterThan(many, 4.95)
    }

    func testVerdictThresholds() {
        XCTAssertEqual(Verdict.from(score: 92), .mustVisit)
        XCTAssertEqual(Verdict.from(score: 85), .mustVisit)
        XCTAssertEqual(Verdict.from(score: 72), .worthIt)
        XCTAssertEqual(Verdict.from(score: 55), .okay)
        XCTAssertEqual(Verdict.from(score: 12), .skip)
    }

    func testMaxPointsSumTo100() {
        XCTAssertEqual(Criterion.allCases.reduce(0) { $0 + $1.maxPoints }, 100)
    }

    func testLenientFindingsParsing() throws {
        let findings = try ClaudeResearchClient.parseFindings(from: "```json\n" + Fixtures.findingsJSON + "\n```")
        XCTAssertEqual(findings.tabelogRating, 3.72)            // string coerced to number
        XCTAssertEqual(findings.typicalSpendPerPersonJPY, 1200)
        XCTAssertEqual(findings.evidence.count, 2)
        XCTAssertEqual(findings.evidence[1].platform, .instagram) // case-insensitive
        XCTAssertNil(findings.evidence[1].url)                    // empty url dropped
    }

    func testMissingFieldsFallBackToNeutral() throws {
        let findings = try ClaudeResearchClient.parseFindings(from: #"{"menuQualityScore": 140}"#)
        XCTAssertEqual(findings.menuQualityScore, 100)   // clamped
        XCTAssertEqual(findings.priceFairnessScore, 50)  // default
        XCTAssertEqual(findings.touristTrapRisk, 0)
    }

    func testTouristTrapIsPenalized() throws {
        let restaurant = Restaurant(id: "t", name: "Trap", rating: 4.0, userRatingCount: 400, priceLevel: .veryExpensive)
        let reviews = (0..<5).map { _ in Review(rating: 4, text: "ok", languageCode: "en") }
        var findings = try ClaudeResearchClient.parseFindings(from: Fixtures.findingsJSON)
        findings.touristTrapRisk = 100
        let engine = ScoringEngine()
        let input = ScoringEngine.Input(details: PlaceDetails(restaurant: restaurant, reviews: reviews), videos: [], findings: findings)
        XCTAssertEqual(engine.touristTrapPenalty(input), 10)

        findings.touristTrapRisk = 0
        let clean = ScoringEngine.Input(details: PlaceDetails(restaurant: restaurant, reviews: reviews), videos: [], findings: findings)
        XCTAssertEqual(engine.touristTrapPenalty(clean), 3) // hard-data red flag only
    }
}

final class ClientTests: XCTestCase {
    func testGooglePlaceDetailsDecoding() async throws {
        let client = GooglePlacesClient(apiKey: "k", http: MockHTTPClient(routes: [("places/abc123", Fixtures.placeDetails)]))
        let details = try await client.details(placeID: "abc123")
        XCTAssertEqual(details.restaurant.name, "Menya Test")
        XCTAssertEqual(details.restaurant.priceLevel, .inexpensive)
        XCTAssertEqual(details.restaurant.priceRangeText, "¥1,000–¥2,000")
        XCTAssertEqual(details.restaurant.categoryLabel, "Ramen Restaurant")
        XCTAssertEqual(details.reviews.filter(\.isJapanese).count, 2)
    }

    func testMissingKeyThrows() async {
        let client = GooglePlacesClient(apiKey: "", http: MockHTTPClient(routes: []))
        do { _ = try await client.searchRestaurants(query: "ramen"); XCTFail("should throw") }
        catch { XCTAssertEqual(error as? HonmonoError, .missingAPIKey("Google Places")) }
    }

    func testYouTubeAreaHintAndJapaneseDetection() async throws {
        XCTAssertEqual(YouTubeClient.areaHint(from: "1-2-3 Jinnan, Shibuya, Tokyo 150-0041, Japan"), "Shibuya")
        let client = YouTubeClient(apiKey: "k", http: MockHTTPClient(routes: [
            ("youtube/v3/search", Fixtures.youtubeSearch), ("youtube/v3/videos", Fixtures.youtubeStats)
        ]))
        let videos = try await client.videos(about: Restaurant(id: "a", name: "Menya Test"))
        XCTAssertEqual(videos.count, 2)
        XCTAssertTrue(videos[0].isJapanese)
        XCTAssertFalse(videos[1].isJapanese)
        XCTAssertEqual(videos[1].title, "Best ramen in Tokyo & more")
        XCTAssertEqual(videos[0].viewCount, 120000)
    }

    func testEndToEndPipeline() async throws {
        let http = MockHTTPClient(routes: [
            ("places/abc123", Fixtures.placeDetails),
            ("youtube/v3/search", Fixtures.youtubeSearch),
            ("youtube/v3/videos", Fixtures.youtubeStats),
            ("api.anthropic.com", Fixtures.claudeResponse)
        ])
        let coordinator = ResearchCoordinator(
            places: GooglePlacesClient(apiKey: "g", http: http),
            youtube: YouTubeClient(apiKey: "y", http: http),
            researcher: ClaudeResearchClient(apiKey: "c", http: http),
            language: .english
        )
        let evaluation = try await coordinator.evaluate(placeID: "abc123")
        XCTAssertEqual(evaluation.breakdown.count, 4)
        XCTAssertGreaterThanOrEqual(evaluation.totalScore, 80)
        XCTAssertLessThanOrEqual(evaluation.totalScore, 100)
        XCTAssertEqual(evaluation.touristTrapPenalty, 0)
        XCTAssertTrue(evaluation.evidence.contains { $0.url == "https://www.instagram.com/p/xyz" }) // citation merged
        for score in evaluation.breakdown {
            XCTAssertLessThanOrEqual(score.points, score.criterion.maxPoints)
            XCTAssertGreaterThanOrEqual(score.points, 0)
        }
    }
}
