import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// YouTube Data API v3 — finds videos about a restaurant and their view counts.
public struct YouTubeClient: Sendable {
    public let apiKey: String
    public let http: HTTPClient

    public init(apiKey: String, http: HTTPClient = URLSessionHTTPClient()) {
        self.apiKey = apiKey; self.http = http
    }

    public func videos(about restaurant: Restaurant, maxResults: Int = 15) async throws -> [YouTubeVideo] {
        guard !apiKey.isEmpty else { throw HonmonoError.missingAPIKey("YouTube") }
        let area = Self.areaHint(from: restaurant.address)
        let query = [restaurant.name, area].compactMap { $0 }.joined(separator: " ")

        var search = URLComponents(string: "https://www.googleapis.com/youtube/v3/search")!
        search.queryItems = [
            .init(name: "part", value: "snippet"),
            .init(name: "type", value: "video"),
            .init(name: "q", value: query),
            .init(name: "maxResults", value: String(maxResults)),
            .init(name: "regionCode", value: "JP"),
            .init(name: "relevanceLanguage", value: "ja"),
            .init(name: "key", value: apiKey)
        ]
        let (searchData, _) = try await http.send(URLRequest(url: search.url!))
        let searchResult: SearchResponse
        do { searchResult = try JSONDecoder().decode(SearchResponse.self, from: searchData) }
        catch { throw HonmonoError.decoding(String(describing: error)) }

        let items = searchResult.items.filter { $0.id.videoId != nil }
        guard !items.isEmpty else { return [] }

        // View counts
        var stats = URLComponents(string: "https://www.googleapis.com/youtube/v3/videos")!
        stats.queryItems = [
            .init(name: "part", value: "statistics"),
            .init(name: "id", value: items.compactMap { $0.id.videoId }.joined(separator: ",")),
            .init(name: "key", value: apiKey)
        ]
        var viewCounts: [String: Int] = [:]
        if let statsResponse = try? await http.send(URLRequest(url: stats.url!)),
           let statsResult = try? JSONDecoder().decode(StatsResponse.self, from: statsResponse.0) {
            for item in statsResult.items {
                if let views = item.statistics?.viewCount.flatMap(Int.init) { viewCounts[item.id] = views }
            }
        }

        let iso = ISO8601DateFormatter()
        return items.compactMap { item in
            guard let videoID = item.id.videoId else { return nil }
            let title = Self.unescapeHTML(item.snippet.title)
            return YouTubeVideo(id: videoID,
                                title: title,
                                channelTitle: Self.unescapeHTML(item.snippet.channelTitle),
                                publishedAt: item.snippet.publishedAt.flatMap { iso.date(from: $0) },
                                viewCount: viewCounts[videoID],
                                isJapanese: title.containsJapanese)
        }
    }

    /// Picks a short area hint (ward / city) from a Japanese address to disambiguate chains.
    static func areaHint(from address: String?) -> String? {
        guard let address else { return nil }
        let parts = address.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
        // English formatted addresses look like "1-2-3 Jinnan, Shibuya, Tokyo 150-0041, Japan"
        if parts.count >= 3 { return parts[parts.count - 3] }
        return nil
    }

    static func unescapeHTML(_ string: String) -> String {
        var result = string
        let entities = ["&amp;": "&", "&quot;": "\"", "&#39;": "'", "&lt;": "<", "&gt;": ">"]
        for (entity, char) in entities { result = result.replacingOccurrences(of: entity, with: char) }
        return result
    }

    struct SearchResponse: Decodable {
        struct Item: Decodable {
            struct ID: Decodable { let videoId: String? }
            struct Snippet: Decodable { let title: String; let channelTitle: String; let publishedAt: String? }
            let id: ID
            let snippet: Snippet
        }
        let items: [Item]
    }

    struct StatsResponse: Decodable {
        struct Item: Decodable {
            struct Statistics: Decodable { let viewCount: String? }
            let id: String
            let statistics: Statistics?
        }
        let items: [Item]
    }
}
