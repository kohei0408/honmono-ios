import SwiftUI
import CoreLocation
import HonmonoCore

struct SearchView: View {
    @Environment(AppSettings.self) private var settings
    @Environment(HistoryStore.self) private var history
    @Environment(LocationProvider.self) private var location

    @State private var query = ""
    @State private var nearMe = true
    @State private var results: [Restaurant] = []
    @State private var isSearching = false
    @State private var errorMessage: String?

    private let quickPicks = ["Ramen", "Sushi", "Izakaya", "Yakiniku", "Tempura", "Udon", "Tonkatsu", "Wagyu"]

    var body: some View {
        NavigationStack {
            List {
                if !settings.isConfigured {
                    Section {
                        Label("Add your API keys in Settings to start researching.", systemImage: "key.fill")
                            .foregroundStyle(.secondary)
                    }
                }

                Section {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack {
                            ForEach(quickPicks, id: \.self) { pick in
                                Button(pick) { query = pick; Task { await search() } }
                                    .buttonStyle(.bordered)
                                    .buttonBorderShape(.capsule)
                            }
                        }
                        .padding(.vertical, 4)
                    }
                    Toggle(isOn: $nearMe) { Label("Near me", systemImage: "location.fill") }
                }

                if let errorMessage {
                    Section { Text(errorMessage).foregroundStyle(.red).font(.callout) }
                }

                Section(results.isEmpty ? "" : "Results") {
                    ForEach(results) { restaurant in
                        NavigationLink(value: restaurant) {
                            RestaurantRow(restaurant: restaurant, score: history.latest(for: restaurant.id)?.totalScore)
                        }
                    }
                }
            }
            .overlay {
                if isSearching { ProgressView("Searching…") }
                else if results.isEmpty && errorMessage == nil {
                    ContentUnavailableView("Find a restaurant",
                                           systemImage: "magnifyingglass",
                                           description: Text("Search by name, dish or area — e.g. “Ichiran Shibuya” or “sushi Ginza”. Then let Honmono score whether it's truly worth a visit."))
                }
            }
            .navigationTitle("Honmono")
            .searchable(text: $query, prompt: "Restaurant, dish or area")
            .onSubmit(of: .search) { Task { await search() } }
            .navigationDestination(for: Restaurant.self) { RestaurantDetailView(restaurant: $0) }
        }
    }

    private func search() async {
        let text = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        isSearching = true
        errorMessage = nil
        defer { isSearching = false }
        do {
            var coordinate: GooglePlacesClient.Coordinate?
            if nearMe, let here = await location.currentCoordinate() {
                coordinate = .init(latitude: here.latitude, longitude: here.longitude)
            }
            results = try await settings.placesClient.searchRestaurants(query: text, near: coordinate)
            if results.isEmpty { errorMessage = HonmonoError.noResult.localizedDescription }
        } catch {
            results = []
            errorMessage = error.localizedDescription
        }
    }
}

struct RestaurantRow: View {
    let restaurant: Restaurant
    var score: Int?

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(restaurant.name).font(.headline)
                HStack(spacing: 8) {
                    if let rating = restaurant.rating {
                        Label(String(format: "%.1f", rating), systemImage: "star.fill")
                            .labelStyle(.titleAndIcon)
                            .foregroundStyle(.orange)
                    }
                    if let count = restaurant.userRatingCount { Text("(\(count))").foregroundStyle(.secondary) }
                    if let price = restaurant.priceLevel { Text(price.symbol).foregroundStyle(.secondary) }
                    if let category = restaurant.categoryLabel { Text(category).foregroundStyle(.secondary).lineLimit(1) }
                }
                .font(.caption)
                if let address = restaurant.address {
                    Text(address).font(.caption2).foregroundStyle(.tertiary).lineLimit(1)
                }
            }
            Spacer()
            if let score { ScoreBadge(score: score) }
        }
    }
}

struct ScoreBadge: View {
    let score: Int
    var body: some View {
        Text("\(score)")
            .font(.system(.headline, design: .rounded).weight(.bold))
            .foregroundStyle(.white)
            .frame(width: 40, height: 40)
            .background(Theme.color(forScore: score), in: RoundedRectangle(cornerRadius: 10))
            .accessibilityLabel("Score \(score) out of 100")
    }
}
