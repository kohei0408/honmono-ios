import SwiftUI
import HonmonoCore

struct SettingsView: View {
    @Environment(AppSettings.self) private var settings

    var body: some View {
        @Bindable var settings = settings
        NavigationStack {
            Form {
                Section {
                    Picker("Result language", selection: $settings.language) {
                        ForEach(OutputLanguage.allCases) { Text($0.displayName).tag($0) }
                    }
                } footer: {
                    Text("Reasons and tips are written in this language.")
                }

                Section {
                    SecureField("Google Places API key", text: $settings.googleKey)
                    SecureField("YouTube Data API key (optional)", text: $settings.youtubeKey)
                    SecureField("Anthropic API key", text: $settings.anthropicKey)
                    TextField("Claude model", text: $settings.claudeModel)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                } header: {
                    Text("API keys")
                } footer: {
                    Text("Keys are stored in the iOS Keychain on this device. If the YouTube key is empty, the Google key is used (enable “YouTube Data API v3” on the same Google Cloud project).")
                }

                Section("Get keys") {
                    Link("Google Places API (New)", destination: URL(string: "https://console.cloud.google.com/apis/library/places.googleapis.com")!)
                    Link("YouTube Data API v3", destination: URL(string: "https://console.cloud.google.com/apis/library/youtube.googleapis.com")!)
                    Link("Anthropic Console", destination: URL(string: "https://console.anthropic.com/settings/keys")!)
                }

                Section("How the score works") {
                    ScoreRuleRow(title: "Loved by locals", detail: "Tabelog score, share of Japanese reviews, Japanese YouTube/Instagram/TikTok buzz", points: 30)
                    ScoreRuleRow(title: "Review quality", detail: "Google rating (adjusted for number of ratings) + sentiment across platforms", points: 25)
                    ScoreRuleRow(title: "Fair price", detail: "Menu prices vs. quality, portion and area; tourist pricing is penalized", points: 20)
                    ScoreRuleRow(title: "Menu quality", detail: "Specialty, ingredients and authenticity from the website and posts", points: 25)
                    Text("Up to −10 points when the place looks like a tourist trap.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
            }
            .navigationTitle("Settings")
        }
    }
}

private struct ScoreRuleRow: View {
    let title: String
    let detail: String
    let points: Int

    var body: some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.subheadline.bold())
                Text(detail).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            Text("\(points) pt").font(.subheadline.monospacedDigit())
        }
    }
}

struct HistoryView: View {
    @Environment(HistoryStore.self) private var history

    var body: some View {
        NavigationStack {
            List {
                ForEach(history.evaluations) { evaluation in
                    NavigationLink {
                        ScrollView { ScoreCardView(evaluation: evaluation).padding() }
                            .navigationTitle(evaluation.restaurant.name)
                            .navigationBarTitleDisplayMode(.inline)
                    } label: {
                        RestaurantRow(restaurant: evaluation.restaurant, score: evaluation.totalScore)
                    }
                }
                .onDelete { history.delete(at: $0) }
            }
            .overlay {
                if history.evaluations.isEmpty {
                    ContentUnavailableView("No scores yet", systemImage: "star.square",
                                           description: Text("Restaurants you research appear here."))
                }
            }
            .navigationTitle("Scored")
        }
    }
}
