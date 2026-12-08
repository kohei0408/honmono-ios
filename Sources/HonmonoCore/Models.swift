import Foundation

// MARK: - Restaurant (from Google Places)

public struct Restaurant: Identifiable, Codable, Hashable, Sendable {
    public let id: String              // Google place id
    public var name: String
    public var address: String?
    public var latitude: Double?
    public var longitude: Double?
    public var rating: Double?         // Google rating 1.0-5.0
    public var userRatingCount: Int?
    public var priceLevel: PriceLevel?
    public var priceRangeText: String?  // e.g. "¥1,000–2,000"
    public var websiteURL: URL?
    public var googleMapsURL: URL?
    public var primaryType: String?     // e.g. "ramen_restaurant"
    public var photoName: String?       // Places photo resource name

    public init(id: String, name: String, address: String? = nil, latitude: Double? = nil, longitude: Double? = nil,
                rating: Double? = nil, userRatingCount: Int? = nil, priceLevel: PriceLevel? = nil,
                priceRangeText: String? = nil, websiteURL: URL? = nil, googleMapsURL: URL? = nil,
                primaryType: String? = nil, photoName: String? = nil) {
        self.id = id; self.name = name; self.address = address
        self.latitude = latitude; self.longitude = longitude
        self.rating = rating; self.userRatingCount = userRatingCount
        self.priceLevel = priceLevel; self.priceRangeText = priceRangeText
        self.websiteURL = websiteURL; self.googleMapsURL = googleMapsURL
        self.primaryType = primaryType; self.photoName = photoName
    }

    /// Human readable category, e.g. "ramen_restaurant" -> "Ramen Restaurant"
    public var categoryLabel: String? {
        guard let primaryType else { return nil }
        return primaryType.split(separator: "_").map { $0.capitalized }.joined(separator: " ")
    }
}

public enum PriceLevel: String, Codable, Sendable, CaseIterable {
    case free = "PRICE_LEVEL_FREE"
    case inexpensive = "PRICE_LEVEL_INEXPENSIVE"
    case moderate = "PRICE_LEVEL_MODERATE"
    case expensive = "PRICE_LEVEL_EXPENSIVE"
    case veryExpensive = "PRICE_LEVEL_VERY_EXPENSIVE"

    public var symbol: String {
        switch self {
        case .free: return "Free"
        case .inexpensive: return "¥"
        case .moderate: return "¥¥"
        case .expensive: return "¥¥¥"
        case .veryExpensive: return "¥¥¥¥"
        }
    }
}

public struct Review: Codable, Hashable, Sendable {
    public var rating: Double
    public var text: String
    public var languageCode: String?   // language of the ORIGINAL review text
    public var relativeTime: String?

    public init(rating: Double, text: String, languageCode: String?, relativeTime: String? = nil) {
        self.rating = rating; self.text = text; self.languageCode = languageCode; self.relativeTime = relativeTime
    }

    public var isJapanese: Bool { languageCode?.lowercased().hasPrefix("ja") ?? false }
}

public struct PlaceDetails: Codable, Hashable, Sendable {
    public var restaurant: Restaurant
    public var reviews: [Review]
    public var editorialSummary: String?

    public init(restaurant: Restaurant, reviews: [Review], editorialSummary: String? = nil) {
        self.restaurant = restaurant; self.reviews = reviews; self.editorialSummary = editorialSummary
    }
}

// MARK: - YouTube

public struct YouTubeVideo: Codable, Hashable, Sendable, Identifiable {
    public var id: String
    public var title: String
    public var channelTitle: String
    public var publishedAt: Date?
    public var viewCount: Int?
    public var isJapanese: Bool          // heuristically: title contains Japanese characters

    public init(id: String, title: String, channelTitle: String, publishedAt: Date?, viewCount: Int?, isJapanese: Bool) {
        self.id = id; self.title = title; self.channelTitle = channelTitle
        self.publishedAt = publishedAt; self.viewCount = viewCount; self.isJapanese = isJapanese
    }

    public var url: URL { URL(string: "https://www.youtube.com/watch?v=\(id)")! }
}

// MARK: - AI web research (Instagram / TikTok / website / Tabelog / YouTube)

public enum SourcePlatform: String, Codable, Sendable, CaseIterable {
    case instagram, tiktok, website, youtube, tabelog, google, other

    public var label: String {
        switch self {
        case .instagram: return "Instagram"
        case .tiktok: return "TikTok"
        case .website: return "Official site"
        case .youtube: return "YouTube"
        case .tabelog: return "Tabelog"
        case .google: return "Google Maps"
        case .other: return "Web"
        }
    }
}

public struct Evidence: Codable, Hashable, Sendable {
    public var platform: SourcePlatform
    public var summary: String
    public var url: String?

    public init(platform: SourcePlatform, summary: String, url: String? = nil) {
        self.platform = platform; self.summary = summary; self.url = url
    }
}

/// Structured findings returned by the AI researcher. Sub-scores are 0-100.
public struct AIResearchFindings: Codable, Hashable, Sendable {
    public var japanesePopularityScore: Int
    public var japanesePopularityReason: String
    public var tabelogRating: Double?            // e.g. 3.58, nil if not found
    public var tabelogReviewCount: Int?
    public var priceFairnessScore: Int
    public var priceFairnessReason: String
    public var typicalSpendPerPersonJPY: Int?
    public var menuQualityScore: Int
    public var menuQualityReason: String
    public var signatureDishes: [String]
    public var reviewSentimentScore: Int
    public var reviewSentimentReason: String
    public var touristTrapRisk: Int              // 0 (none) - 100 (very likely tourist trap)
    public var touristTrapReason: String
    public var tipsForVisitors: [String]
    public var evidence: [Evidence]

    public init(japanesePopularityScore: Int, japanesePopularityReason: String, tabelogRating: Double?, tabelogReviewCount: Int?,
                priceFairnessScore: Int, priceFairnessReason: String, typicalSpendPerPersonJPY: Int?,
                menuQualityScore: Int, menuQualityReason: String, signatureDishes: [String],
                reviewSentimentScore: Int, reviewSentimentReason: String,
                touristTrapRisk: Int, touristTrapReason: String, tipsForVisitors: [String], evidence: [Evidence]) {
        self.japanesePopularityScore = japanesePopularityScore; self.japanesePopularityReason = japanesePopularityReason
        self.tabelogRating = tabelogRating; self.tabelogReviewCount = tabelogReviewCount
        self.priceFairnessScore = priceFairnessScore; self.priceFairnessReason = priceFairnessReason
        self.typicalSpendPerPersonJPY = typicalSpendPerPersonJPY
        self.menuQualityScore = menuQualityScore; self.menuQualityReason = menuQualityReason
        self.signatureDishes = signatureDishes
        self.reviewSentimentScore = reviewSentimentScore; self.reviewSentimentReason = reviewSentimentReason
        self.touristTrapRisk = touristTrapRisk; self.touristTrapReason = touristTrapReason
        self.tipsForVisitors = tipsForVisitors; self.evidence = evidence
    }
}

// MARK: - Final evaluation

public enum Criterion: String, Codable, Sendable, CaseIterable {
    case japanesePopularity
    case reviews
    case priceFairness
    case menuQuality

    /// Max points of this criterion (total = 100)
    public var maxPoints: Double {
        switch self {
        case .japanesePopularity: return 30
        case .reviews: return 25
        case .priceFairness: return 20
        case .menuQuality: return 25
        }
    }

    public var title: String {
        switch self {
        case .japanesePopularity: return "Loved by locals"
        case .reviews: return "Review quality"
        case .priceFairness: return "Fair price"
        case .menuQuality: return "Menu quality"
        }
    }

    public var titleJA: String {
        switch self {
        case .japanesePopularity: return "日本人人気"
        case .reviews: return "口コミ評価"
        case .priceFairness: return "価格の妥当性"
        case .menuQuality: return "メニューの質"
        }
    }
}

public struct CriterionScore: Codable, Hashable, Sendable, Identifiable {
    public var criterion: Criterion
    public var points: Double       // 0...criterion.maxPoints
    public var reasons: [String]
    public var id: String { criterion.rawValue }

    public var ratio: Double { criterion.maxPoints == 0 ? 0 : points / criterion.maxPoints }
}

public enum Verdict: String, Codable, Sendable {
    case mustVisit, worthIt, okay, skip

    public static func from(score: Int) -> Verdict {
        switch score {
        case 85...: return .mustVisit
        case 70..<85: return .worthIt
        case 50..<70: return .okay
        default: return .skip
        }
    }

    public var title: String {
        switch self {
        case .mustVisit: return "Must visit"
        case .worthIt: return "Worth the trip"
        case .okay: return "Okay if nearby"
        case .skip: return "Skip it"
        }
    }

    public var titleJA: String {
        switch self {
        case .mustVisit: return "絶対行くべき"
        case .worthIt: return "行く価値あり"
        case .okay: return "近くなら"
        case .skip: return "おすすめしない"
        }
    }
}

public struct Evaluation: Codable, Hashable, Sendable, Identifiable {
    public var id: UUID
    public var restaurant: Restaurant
    public var totalScore: Int                 // 0-100
    public var verdict: Verdict
    public var breakdown: [CriterionScore]
    public var touristTrapPenalty: Int         // points subtracted
    public var confidence: Double              // 0-1, how much data backed the score
    public var signatureDishes: [String]
    public var tips: [String]
    public var evidence: [Evidence]
    public var youtubeVideos: [YouTubeVideo]
    public var createdAt: Date

    public init(id: UUID = UUID(), restaurant: Restaurant, totalScore: Int, verdict: Verdict, breakdown: [CriterionScore],
                touristTrapPenalty: Int, confidence: Double, signatureDishes: [String], tips: [String],
                evidence: [Evidence], youtubeVideos: [YouTubeVideo], createdAt: Date = Date()) {
        self.id = id; self.restaurant = restaurant; self.totalScore = totalScore; self.verdict = verdict
        self.breakdown = breakdown; self.touristTrapPenalty = touristTrapPenalty; self.confidence = confidence
        self.signatureDishes = signatureDishes; self.tips = tips; self.evidence = evidence
        self.youtubeVideos = youtubeVideos; self.createdAt = createdAt
    }
}

public enum OutputLanguage: String, Codable, Sendable, CaseIterable, Identifiable {
    case english = "en", japanese = "ja", chineseSimplified = "zh-Hans", chineseTraditional = "zh-Hant", korean = "ko", french = "fr", spanish = "es"
    public var id: String { rawValue }
    public var displayName: String {
        switch self {
        case .english: return "English"
        case .japanese: return "日本語"
        case .chineseSimplified: return "简体中文"
        case .chineseTraditional: return "繁體中文"
        case .korean: return "한국어"
        case .french: return "Français"
        case .spanish: return "Español"
        }
    }
}
