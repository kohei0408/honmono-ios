import SwiftUI
import HonmonoCore

struct RestaurantDetailView: View {
    let restaurant: Restaurant

    @Environment(AppSettings.self) private var settings
    @Environment(HistoryStore.self) private var history

    @State private var evaluation: Evaluation?
    @State private var currentStep: ResearchCoordinator.Step?
    @State private var completedSteps: Set<ResearchCoordinator.Step> = []
    @State private var errorMessage: String?

    private var isResearching: Bool { currentStep != nil }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                header

                if let evaluation {
                    ScoreCardView(evaluation: evaluation)
                    Button {
                        Task { await runResearch() }
                    } label: {
                        Label("Research again", systemImage: "arrow.clockwise")
                    }
                    .buttonStyle(.bordered)
                    .disabled(isResearching)
                } else if !isResearching {
                    researchButton
                }

                if isResearching { progressView }

                if let errorMessage {
                    Text(errorMessage).foregroundStyle(.red).font(.callout)
                }
            }
            .padding()
        }
        .navigationTitle(restaurant.name)
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { evaluation = evaluation ?? history.latest(for: restaurant.id) }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let photoName = restaurant.photoName, let url = settings.placesClient.photoURL(photoName: photoName) {
                AsyncImage(url: url) { image in
                    image.resizable().scaledToFill()
                } placeholder: {
                    Rectangle().fill(.quaternary)
                }
                .frame(height: 200)
                .frame(maxWidth: .infinity)
                .clipShape(RoundedRectangle(cornerRadius: 16))
            }
            Text(restaurant.name).font(.title2.bold())
            RestaurantRow(restaurant: restaurant)
            HStack {
                if let maps = restaurant.googleMapsURL {
                    Link(destination: maps) { Label("Map", systemImage: "map") }
                }
                if let site = restaurant.websiteURL {
                    Link(destination: site) { Label("Website", systemImage: "safari") }
                }
            }
            .buttonStyle(.bordered)
        }
    }

    private var researchButton: some View {
        VStack(alignment: .leading, spacing: 8) {
            Button {
                Task { await runResearch() }
            } label: {
                Label("Is it worth visiting? Score it", systemImage: "sparkle.magnifyingglass")
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
            }
            .buttonStyle(.borderedProminent)
            .disabled(!settings.isConfigured)
            Text("Honmono checks Google reviews, YouTube, Instagram, TikTok, the official website and Tabelog, then scores the place out of 100. Takes about 30–90 seconds.")
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
    }

    private var progressView: some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(ResearchCoordinator.Step.allCases, id: \.self) { step in
                HStack(spacing: 10) {
                    if completedSteps.contains(step) {
                        Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                    } else if currentStep == step {
                        ProgressView()
                    } else {
                        Image(systemName: "circle").foregroundStyle(.tertiary)
                    }
                    Text(step.title)
                        .foregroundStyle(currentStep == step ? .primary : .secondary)
                }
            }
        }
        .padding()
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 14))
    }

    @MainActor
    private func runResearch() async {
        errorMessage = nil
        completedSteps = []
        currentStep = .google
        let coordinator = settings.makeCoordinator()
        do {
            let result = try await coordinator.evaluate(placeID: restaurant.id) { step in
                await MainActor.run {
                    if let previous = currentStep, previous != step { completedSteps.insert(previous) }
                    currentStep = step
                }
            }
            withAnimation(.spring) { evaluation = result }
            history.save(result)
        } catch {
            errorMessage = error.localizedDescription
        }
        currentStep = nil
    }
}
