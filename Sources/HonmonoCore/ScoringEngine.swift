import Foundation

/// Combines hard data (Google, Tabelog, YouTube) with the AI's qualitative research into a 0-100 score.
///
/// Weighting (total 100):
/// - Loved by locals (日本人人気)   30
/// - Review quality (口コミ評価)    25
/// - Fair price (価格の妥当性)      20
/// - Menu quality (メニューの質)    25
/// Minus up to 10 points when the place looks like a tourist trap.
public struct ScoringEngine: Sendable {
    public var language: OutputLanguage

    public init(language: OutputLanguage = .english) { self.language = language }

    public struct Input: Sendable {
        public var details: PlaceDetails
        public var videos: [YouTubeVideo]
        public var findings: AIResearchFindings
        public init(details: PlaceDetails, videos: [YouTubeVideo], findings: AIResearchFindings) {
            self.details = details; self.videos = videos; self.findings = findings
        }
    }

    public func evaluate(_ input: Input) -> Evaluation {
        let restaurant = input.details.restaurant
        let findings = input.findings

        let breakdown = [
            japanesePopularity(input),
            reviews(input),
            priceFairness(input),
            menuQuality(input)
        ]
        let penalty = touristTrapPenalty(input)
        let raw = breakdown.reduce(0) { $0 + $1.points } - Double(penalty)
        let total = Int(min(100, max(0, raw)).rounded())

        var tips = findings.tipsForVisitors
        if penalty > 0, !findings.touristTrapReason.isEmpty {
            tips.insert("⚠️ " + findings.touristTrapReason, at: 0)
        }

        return Evaluation(
            restaurant: restaurant,
            totalScore: total,
            verdict: Verdict.from(score: total),
            breakdown: breakdown,
            touristTrapPenalty: penalty,
            confidence: confidence(input),
            signatureDishes: findings.signatureDishes,
            tips: tips,
            evidence: findings.evidence,
            youtubeVideos: input.videos
        )
    }

    // MARK: - Criteria

    func japanesePopularity(_ input: Input) -> CriterionScore {
        let findings = input.findings
        var parts: [(score: Double, weight: Double)] = [(Double(findings.japanesePopularityScore), 0.5)]
        var reasons: [String] = []
        if !findings.japanesePopularityReason.isEmpty { reasons.append(findings.japanesePopularityReason) }

        if let tabelog = findings.tabelogRating {
            parts.append((Self.tabelogToScore(tabelog), 0.3))
            let count = findings.tabelogReviewCount.map { text(" (\($0) reviews)", "（口コミ\($0)件）") } ?? ""
            reasons.append(text("Tabelog \(String(format: "%.2f", tabelog))\(count) — \(tabelogLabel(tabelog))",
                                "食べログ \(String(format: "%.2f", tabelog))\(count) — \(tabelogLabel(tabelog))"))
        }

        let reviews = input.details.reviews
        let japaneseVideos = input.videos.filter(\.isJapanese).count
        if !reviews.isEmpty || !input.videos.isEmpty {
            let reviewShare = reviews.isEmpty ? 0.5 : Double(reviews.filter(\.isJapanese).count) / Double(reviews.count)
            let videoSignal = min(100, Double(japaneseVideos) * 15)
            parts.append((reviewShare * 100 * 0.5 + videoSignal * 0.5, 0.2))
            if !reviews.isEmpty {
                reasons.append(text("\(reviews.filter(\.isJapanese).count)/\(reviews.count) sampled Google reviews are written in Japanese",
                                    "Googleの口コミサンプル\(reviews.count)件中\(reviews.filter(\.isJapanese).count)件が日本語"))
            }
            if japaneseVideos > 0 {
                reasons.append(text("\(japaneseVideos) Japanese YouTube videos feature it",
                                    "日本語のYouTube動画が\(japaneseVideos)本"))
            }
        }
        return CriterionScore(criterion: .japanesePopularity, points: Self.weighted(parts) / 100 * Criterion.japanesePopularity.maxPoints, reasons: reasons)
    }

    func reviews(_ input: Input) -> CriterionScore {
        let restaurant = input.details.restaurant
        let findings = input.findings
        var parts: [(score: Double, weight: Double)] = [(Double(findings.reviewSentimentScore), 0.4)]
        var reasons: [String] = []

        if let rating = restaurant.rating, let count = restaurant.userRatingCount, count > 0 {
            let adjusted = Self.bayesianRating(rating: rating, count: count)
            parts.append((Self.googleRatingToScore(adjusted), 0.6))
            reasons.append(text("Google \(String(format: "%.1f", rating))★ from \(count) ratings",
                                "Google \(String(format: "%.1f", rating))★（\(count)件）"))
        }
        if !findings.reviewSentimentReason.isEmpty { reasons.append(findings.reviewSentimentReason) }
        return CriterionScore(criterion: .reviews, points: Self.weighted(parts) / 100 * Criterion.reviews.maxPoints, reasons: reasons)
    }

    func priceFairness(_ input: Input) -> CriterionScore {
        let restaurant = input.details.restaurant
        let findings = input.findings
        var reasons: [String] = []
        if !findings.priceFairnessReason.isEmpty { reasons.append(findings.priceFairnessReason) }
        if let spend = findings.typicalSpendPerPersonJPY {
            reasons.append(text("Typical spend: about ¥\(spend) per person", "目安：1人あたり約\(spend)円"))
        } else if let range = restaurant.priceRangeText {
            reasons.append(text("Price range on Google: \(range)", "Googleの価格帯：\(range)"))
        }
        let points = Double(findings.priceFairnessScore) / 100 * Criterion.priceFairness.maxPoints
        return CriterionScore(criterion: .priceFairness, points: points, reasons: reasons)
    }

    func menuQuality(_ input: Input) -> CriterionScore {
        let findings = input.findings
        var parts: [(score: Double, weight: Double)] = [(Double(findings.menuQualityScore), 0.8)]
        if let tabelog = findings.tabelogRating { parts.append((Self.tabelogToScore(tabelog), 0.2)) }
        var reasons: [String] = []
        if !findings.menuQualityReason.isEmpty { reasons.append(findings.menuQualityReason) }
        if !findings.signatureDishes.isEmpty {
            reasons.append(text("Signature: ", "名物：") + findings.signatureDishes.prefix(3).joined(separator: ", "))
        }
        return CriterionScore(criterion: .menuQuality, points: Self.weighted(parts) / 100 * Criterion.menuQuality.maxPoints, reasons: reasons)
    }

    func touristTrapPenalty(_ input: Input) -> Int {
        var penalty = 0.0
        let risk = Double(input.findings.touristTrapRisk)
        if risk > 50 { penalty += (risk - 50) / 50 * 10 }

        // Hard-data red flag: expensive, and none of a decent sample of reviews is Japanese.
        let reviews = input.details.reviews
        let expensive = [PriceLevel.expensive, .veryExpensive].contains(input.details.restaurant.priceLevel ?? .moderate)
        if reviews.count >= 4, reviews.allSatisfy({ !$0.isJapanese }), expensive { penalty += 3 }
        return Int(min(10, penalty).rounded())
    }

    func confidence(_ input: Input) -> Double {
        var value = 0.0
        if let count = input.details.restaurant.userRatingCount { value += min(0.3, Double(count) / 300 * 0.3) }
        if input.findings.tabelogRating != nil { value += 0.25 }
        value += min(0.15, Double(input.videos.count) / 3 * 0.15)
        value += min(0.3, Double(input.findings.evidence.count) / 5 * 0.3)
        return min(1, value)
    }

    // MARK: - Mappings

    static func weighted(_ parts: [(score: Double, weight: Double)]) -> Double {
        let totalWeight = parts.reduce(0) { $0 + $1.weight }
        guard totalWeight > 0 else { return 0 }
        return parts.reduce(0) { $0 + $1.score * $1.weight } / totalWeight
    }

    /// Shrinks ratings with few votes toward a prior (3.9 on Google is roughly "average" in Japan).
    static func bayesianRating(rating: Double, count: Int, prior: Double = 3.9, priorWeight: Double = 50) -> Double {
        (prior * priorWeight + rating * Double(count)) / (priorWeight + Double(count))
    }

    /// Google ratings in Japan cluster around 3.5–4.5.
    static func googleRatingToScore(_ rating: Double) -> Double {
        interpolate(rating, points: [(1.0, 0), (3.0, 10), (3.5, 30), (4.0, 60), (4.3, 80), (4.6, 100)])
    }

    /// Tabelog scores are much more compressed: 3.5 is already very good.
    static func tabelogToScore(_ rating: Double) -> Double {
        interpolate(rating, points: [(1.0, 0), (3.0, 20), (3.3, 50), (3.5, 70), (3.8, 90), (4.0, 100)])
    }

    static func interpolate(_ x: Double, points: [(Double, Double)]) -> Double {
        guard let first = points.first, let last = points.last else { return 0 }
        if x <= first.0 { return first.1 }
        if x >= last.0 { return last.1 }
        for (a, b) in zip(points, points.dropFirst()) where x >= a.0 && x <= b.0 {
            let t = (x - a.0) / (b.0 - a.0)
            return a.1 + t * (b.1 - a.1)
        }
        return last.1
    }

    func tabelogLabel(_ rating: Double) -> String {
        switch rating {
        case 3.8...: return text("excellent, top tier in Japan", "非常に高評価（全国上位）")
        case 3.5..<3.8: return text("very good by Japanese standards", "日本基準でかなり高評価")
        case 3.3..<3.5: return text("good", "良い")
        default: return text("average", "平均的")
        }
    }

    private func text(_ english: String, _ japanese: String) -> String {
        language == .japanese ? japanese : english
    }
}
