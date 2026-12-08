import Foundation

/// Runs the whole pipeline: Google details → YouTube → AI web research (Instagram/TikTok/HP/Tabelog) → score.
public struct ResearchCoordinator: Sendable {
    public enum Step: Int, CaseIterable, Sendable {
        case google, youtube, social, scoring

        public var title: String {
            switch self {
            case .google: return "Reading Google reviews"
            case .youtube: return "Checking YouTube"
            case .social: return "Researching Instagram, TikTok, website & Tabelog"
            case .scoring: return "Calculating the score"
            }
        }
    }

    public let places: GooglePlacesClient
    public let youtube: YouTubeClient?
    public let researcher: ClaudeResearchClient
    public let language: OutputLanguage

    public init(places: GooglePlacesClient, youtube: YouTubeClient?, researcher: ClaudeResearchClient, language: OutputLanguage) {
        self.places = places; self.youtube = youtube; self.researcher = researcher; self.language = language
    }

    public func evaluate(placeID: String, progress: @Sendable (Step) async -> Void = { _ in }) async throws -> Evaluation {
        await progress(.google)
        let details = try await places.details(placeID: placeID)

        await progress(.youtube)
        // YouTube is optional: a missing key or quota error should not block the evaluation.
        let videos: [YouTubeVideo]
        if let youtube, !youtube.apiKey.isEmpty {
            videos = (try? await youtube.videos(about: details.restaurant)) ?? []
        } else {
            videos = []
        }

        await progress(.social)
        let findings = try await researcher.research(.init(details: details, videos: videos, language: language))

        await progress(.scoring)
        return ScoringEngine(language: language).evaluate(.init(details: details, videos: videos, findings: findings))
    }
}
