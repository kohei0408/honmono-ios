import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Uses the Claude Messages API with the server-side web search tool to research a restaurant on
/// Instagram, TikTok, its official website, Tabelog and YouTube, and returns structured findings.
public struct ClaudeResearchClient: Sendable {
    public let apiKey: String
    public let model: String
    public let http: HTTPClient
    public var endpoint = URL(string: "https://api.anthropic.com/v1/messages")!

    public init(apiKey: String, model: String = "claude-sonnet-5-5", http: HTTPClient = URLSessionHTTPClient()) {
        self.apiKey = apiKey; self.model = model; self.http = http
    }

    public struct Context: Sendable {
        public var details: PlaceDetails
        public var videos: [YouTubeVideo]
        public var language: OutputLanguage
        public init(details: PlaceDetails, videos: [YouTubeVideo], language: OutputLanguage) {
            self.details = details; self.videos = videos; self.language = language
        }
    }

    public func research(_ context: Context) async throws -> AIResearchFindings {
        guard !apiKey.isEmpty else { throw HonmonoError.missingAPIKey("Anthropic (Claude)") }

        var messages: [[String: Any]] = [["role": "user", "content": Self.prompt(for: context)]]
        var collectedText = ""
        var citedURLs: [String] = []

        // The server tool may pause long turns ("pause_turn"); continue up to 3 times.
        for _ in 0..<4 {
            let body: [String: Any] = [
                "model": model,
                "max_tokens": 6000,
                "system": Self.systemPrompt,
                "tools": [[
                    "type": "web_search_20250305",
                    "name": "web_search",
                    "max_uses": 10,
                    "user_location": ["type": "approximate", "country": "JP", "timezone": "Asia/Tokyo"]
                ]],
                "messages": messages
            ]
            var request = URLRequest(url: endpoint)
            request.httpMethod = "POST"
            request.timeoutInterval = 180
            request.setValue("application/json", forHTTPHeaderField: "content-type")
            request.setValue(apiKey, forHTTPHeaderField: "x-api-key")
            request.setValue("2023-06-01", forHTTPHeaderField: "anthropic-version")
            request.httpBody = try JSONSerialization.data(withJSONObject: body)

            let (data, _) = try await http.send(request)
            guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let content = json["content"] as? [[String: Any]] else {
                throw HonmonoError.decoding("Unexpected Claude response")
            }
            for block in content where block["type"] as? String == "text" {
                collectedText += (block["text"] as? String ?? "")
                for citation in block["citations"] as? [[String: Any]] ?? [] {
                    if let url = citation["url"] as? String, !citedURLs.contains(url) { citedURLs.append(url) }
                }
            }
            if json["stop_reason"] as? String == "pause_turn" {
                messages.append(["role": "assistant", "content": content])
                collectedText = ""
                continue
            }
            break
        }

        var findings = try Self.parseFindings(from: collectedText)
        // Add cited sources the model did not list explicitly.
        let known = Set(findings.evidence.compactMap(\.url))
        for url in citedURLs where !known.contains(url) && findings.evidence.count < 15 {
            findings.evidence.append(Evidence(platform: Self.platform(for: url), summary: "Cited source", url: url))
        }
        return findings
    }

    // MARK: - Prompting

    static let systemPrompt = """
    You are a meticulous Japanese food researcher helping foreign visitors decide whether a restaurant in Japan \
    is genuinely worth visiting. You must research with the web_search tool before answering. \
    Be skeptical of hype and paid promotion. Distinguish places that Japanese locals truly love from tourist traps \
    (inflated prices, menus aimed only at tourists, reviews mostly from one-time foreign visitors). \
    Never invent ratings, prices or URLs: if you could not find something, use null and lower your confidence in the reasons.
    """

    static func prompt(for context: Context) -> String {
        let r = context.details.restaurant
        let reviews = context.details.reviews
        let japaneseReviews = reviews.filter(\.isJapanese).count
        let reviewLines = reviews.prefix(5).map { "- \(Int($0.rating))★ [\($0.languageCode ?? "?")] \($0.text.prefix(220))" }
            .joined(separator: "\n")
        let videoLines = context.videos.prefix(8).map { "- \($0.title) / \($0.channelTitle) / views: \($0.viewCount.map(String.init) ?? "?")" }
            .joined(separator: "\n")

        return """
        Research this restaurant:
        - Name: \(r.name)
        - Address: \(r.address ?? "unknown")
        - Category: \(r.categoryLabel ?? "unknown")
        - Official website: \(r.websiteURL?.absoluteString ?? "unknown")
        - Google rating: \(r.rating.map { String($0) } ?? "n/a") from \(r.userRatingCount ?? 0) ratings
        - Google price level: \(r.priceLevel?.symbol ?? "n/a"), price range: \(r.priceRangeText ?? "n/a")
        - Sample of Google reviews (\(japaneseReviews)/\(reviews.count) written in Japanese):
        \(reviewLines.isEmpty ? "(none)" : reviewLines)
        - YouTube videos found:
        \(videoLines.isEmpty ? "(none)" : videoLines)

        Steps (use web_search, about 6-10 searches):
        1. Instagram: search Japanese posts/hashtags about this restaurant (e.g. "\(r.name) instagram", "#\(r.name.replacingOccurrences(of: " ", with: ""))").
        2. TikTok: search for TikTok videos about it, note whether creators are Japanese or foreign.
        3. Official website (and menu page): find the menu, dish prices and what makes the food special.
        4. Tabelog (tabelog.com): find the Tabelog score and review count — this is the best signal of Japanese popularity. \
        A Tabelog score of 3.5+ is very good, 3.8+ is excellent, 3.0-3.3 is average.
        5. YouTube: check if Japanese food YouTubers recommend it.

        Then score each item from 0 to 100:
        - japanesePopularityScore: how much Japanese people (not tourists) love and frequent it.
        - reviewSentimentScore: overall quality of reviews across platforms.
        - priceFairnessScore: is the price appropriate for the quality, portion and area? 100 = excellent value. \
        Penalize tourist pricing.
        - menuQualityScore: quality, specialty and authenticity of the menu and ingredients.
        - touristTrapRisk: 0 = local gem, 100 = obvious tourist trap.

        Write every human-readable string (reasons, summaries, tips, dish names may keep the Japanese name in parentheses) \
        in this language: \(context.language.displayName) (\(context.language.rawValue)).

        Answer with ONLY one JSON object, no markdown fences, exactly in this shape:
        {
          "japanesePopularityScore": 0, "japanesePopularityReason": "",
          "tabelogRating": null, "tabelogReviewCount": null,
          "reviewSentimentScore": 0, "reviewSentimentReason": "",
          "priceFairnessScore": 0, "priceFairnessReason": "", "typicalSpendPerPersonJPY": null,
          "menuQualityScore": 0, "menuQualityReason": "", "signatureDishes": [""],
          "touristTrapRisk": 0, "touristTrapReason": "",
          "tipsForVisitors": [""],
          "evidence": [{"platform": "instagram|tiktok|website|youtube|tabelog|google|other", "summary": "", "url": ""}]
        }
        """
    }

    // MARK: - Parsing (lenient: LLM output may miss fields)

    public static func parseFindings(from text: String) throws -> AIResearchFindings {
        guard let start = text.firstIndex(of: "{"), let end = text.lastIndex(of: "}"), start < end else {
            throw HonmonoError.decoding("Claude did not return JSON")
        }
        let jsonString = String(text[start...end])
        guard let object = try? JSONSerialization.jsonObject(with: Data(jsonString.utf8)),
              let raw = object as? [String: Any] else {
            throw HonmonoError.decoding("Invalid research JSON")
        }

        // Lenient readers: the model may return numbers as strings or omit fields.
        func number(_ key: String) -> Double? {
            if let value = raw[key] as? Double { return value }
            if let value = raw[key] as? Int { return Double(value) }
            if let value = raw[key] as? NSNumber { return value.doubleValue }
            if let value = raw[key] as? String { return Double(value.trimmingCharacters(in: .whitespaces)) }
            return nil
        }
        func string(_ key: String) -> String { (raw[key] as? String) ?? "" }
        func strings(_ key: String) -> [String] {
            ((raw[key] as? [Any]) ?? []).compactMap { $0 as? String }.filter { !$0.isEmpty }
        }
        func score(_ key: String, default fallback: Int = 50) -> Int {
            guard let value = number(key), value.isFinite else { return fallback }
            return Int(min(100, max(0, value)).rounded())
        }

        let evidence: [Evidence] = ((raw["evidence"] as? [[String: Any]]) ?? []).compactMap { item in
            guard let summary = item["summary"] as? String, !summary.isEmpty else { return nil }
            let rawURL = item["url"] as? String
            let url = (rawURL?.isEmpty ?? true) ? nil : rawURL
            let source = (item["platform"] as? String).flatMap { SourcePlatform(rawValue: $0.lowercased()) }
                ?? url.map { Self.platform(for: $0) } ?? .other
            return Evidence(platform: source, summary: summary, url: url)
        }

        return AIResearchFindings(
            japanesePopularityScore: score("japanesePopularityScore"),
            japanesePopularityReason: string("japanesePopularityReason"),
            tabelogRating: number("tabelogRating").flatMap { (1.0...5.0).contains($0) ? $0 : nil },
            tabelogReviewCount: number("tabelogReviewCount").map { Int($0) },
            priceFairnessScore: score("priceFairnessScore"),
            priceFairnessReason: string("priceFairnessReason"),
            typicalSpendPerPersonJPY: number("typicalSpendPerPersonJPY").map { Int($0) },
            menuQualityScore: score("menuQualityScore"),
            menuQualityReason: string("menuQualityReason"),
            signatureDishes: strings("signatureDishes"),
            reviewSentimentScore: score("reviewSentimentScore"),
            reviewSentimentReason: string("reviewSentimentReason"),
            touristTrapRisk: score("touristTrapRisk", default: 0),
            touristTrapReason: string("touristTrapReason"),
            tipsForVisitors: strings("tipsForVisitors"),
            evidence: evidence
        )
    }

    static func platform(for url: String) -> SourcePlatform {
        let host = URL(string: url)?.host?.lowercased() ?? url.lowercased()
        if host.contains("instagram") { return .instagram }
        if host.contains("tiktok") { return .tiktok }
        if host.contains("youtube") || host.contains("youtu.be") { return .youtube }
        if host.contains("tabelog") { return .tabelog }
        if host.contains("google") { return .google }
        return .other
    }
}
