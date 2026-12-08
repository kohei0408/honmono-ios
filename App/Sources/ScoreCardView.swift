import SwiftUI
import HonmonoCore

struct ScoreCardView: View {
    let evaluation: Evaluation
    @Environment(AppSettings.self) private var settings

    private var japanese: Bool { settings.language == .japanese }

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            summary
            breakdown
            if !evaluation.signatureDishes.isEmpty { dishes }
            if !evaluation.tips.isEmpty { tips }
            if !evaluation.evidence.isEmpty { sources }
            if !evaluation.youtubeVideos.isEmpty { videos }
            Text("Scored \(evaluation.createdAt.formatted(date: .abbreviated, time: .shortened)) · AI research can be wrong — check the sources.")
                .font(.caption2)
                .foregroundStyle(.tertiary)
        }
    }

    // MARK: Summary

    private var summary: some View {
        HStack(spacing: 20) {
            ScoreRing(score: evaluation.totalScore)
                .frame(width: 120, height: 120)
            VStack(alignment: .leading, spacing: 6) {
                Text(japanese ? evaluation.verdict.titleJA : evaluation.verdict.title)
                    .font(.title2.bold())
                    .foregroundStyle(Theme.color(forScore: evaluation.totalScore))
                Text("Confidence: \(confidenceLabel)")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                if evaluation.touristTrapPenalty > 0 {
                    Label("Tourist-trap risk −\(evaluation.touristTrapPenalty)", systemImage: "exclamationmark.triangle.fill")
                        .font(.footnote.bold())
                        .foregroundStyle(.orange)
                }
            }
        }
        .padding()
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 18))
    }

    private var confidenceLabel: String {
        switch evaluation.confidence {
        case 0.75...: return "High"
        case 0.45..<0.75: return "Medium"
        default: return "Low (limited data)"
        }
    }

    // MARK: Breakdown

    private var breakdown: some View {
        VStack(alignment: .leading, spacing: 14) {
            SectionTitle(text: "Score breakdown")
            ForEach(evaluation.breakdown) { item in
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text(japanese ? item.criterion.titleJA : item.criterion.title).font(.headline)
                        Spacer()
                        Text("\(Int(item.points.rounded())) / \(Int(item.criterion.maxPoints))")
                            .font(.system(.subheadline, design: .rounded).monospacedDigit().bold())
                    }
                    ProgressView(value: item.ratio)
                        .tint(Theme.color(forScore: Int(item.ratio * 100)))
                    ForEach(item.reasons, id: \.self) { reason in
                        Text("• " + reason).font(.footnote).foregroundStyle(.secondary)
                    }
                }
            }
        }
    }

    // MARK: Dishes / tips

    private var dishes: some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionTitle(text: "What to order")
            ForEach(evaluation.signatureDishes, id: \.self) { dish in
                Label(dish, systemImage: "fork.knife.circle.fill")
            }
        }
    }

    private var tips: some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionTitle(text: "Tips for your visit")
            ForEach(evaluation.tips, id: \.self) { tip in
                Label(tip, systemImage: "lightbulb.fill").font(.callout)
            }
        }
    }

    // MARK: Sources

    private var sources: some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionTitle(text: "Sources")
            ForEach(Array(evaluation.evidence.enumerated()), id: \.offset) { _, item in
                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: icon(for: item.platform))
                        .frame(width: 20)
                        .foregroundStyle(Theme.accent)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(item.platform.label).font(.caption.bold())
                        if let urlString = item.url, let url = URL(string: urlString) {
                            Link(item.summary, destination: url).font(.footnote)
                        } else {
                            Text(item.summary).font(.footnote).foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }
    }

    private var videos: some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionTitle(text: "On YouTube")
            ForEach(evaluation.youtubeVideos.prefix(5)) { video in
                Link(destination: video.url) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(video.title).font(.footnote).lineLimit(2)
                        Text(subtitle(for: video))
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
    }

    private func subtitle(for video: YouTubeVideo) -> String {
        guard let views = video.viewCount else { return video.channelTitle }
        return "\(video.channelTitle) · \(views.formatted()) views"
    }

    private func icon(for platform: SourcePlatform) -> String {
        switch platform {
        case .instagram: return "camera"
        case .tiktok: return "music.note"
        case .website: return "globe"
        case .youtube: return "play.rectangle"
        case .tabelog: return "fork.knife"
        case .google: return "mappin.and.ellipse"
        case .other: return "link"
        }
    }
}

struct SectionTitle: View {
    let text: String
    var body: some View {
        Text(text).font(.title3.bold())
    }
}

struct ScoreRing: View {
    let score: Int
    @State private var animated: Double = 0

    var body: some View {
        ZStack {
            Circle().stroke(.quaternary, lineWidth: 12)
            Circle()
                .trim(from: 0, to: animated)
                .stroke(Theme.color(forScore: score), style: StrokeStyle(lineWidth: 12, lineCap: .round))
                .rotationEffect(.degrees(-90))
            VStack(spacing: 0) {
                Text("\(score)")
                    .font(.system(size: 40, weight: .heavy, design: .rounded))
                Text("/ 100").font(.caption).foregroundStyle(.secondary)
            }
        }
        .onAppear { withAnimation(.easeOut(duration: 0.9)) { animated = Double(score) / 100 } }
        .onChange(of: score) { _, newValue in withAnimation { animated = Double(newValue) / 100 } }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Score \(score) out of 100")
    }
}
