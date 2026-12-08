import SwiftUI
import HonmonoCore

@main
struct HonmonoApp: App {
    @State private var settings = AppSettings()
    @State private var history = HistoryStore()
    @State private var location = LocationProvider()

    var body: some Scene {
        WindowGroup {
            TabView {
                SearchView()
                    .tabItem { Label("Explore", systemImage: "fork.knife") }
                HistoryView()
                    .tabItem { Label("Scored", systemImage: "star.square.on.square") }
                SettingsView()
                    .tabItem { Label("Settings", systemImage: "gearshape") }
            }
            .tint(Theme.accent)
            .environment(settings)
            .environment(history)
            .environment(location)
        }
    }
}

enum Theme {
    /// Vermilion (朱色), the color of torii gates.
    static let accent = Color(red: 0.85, green: 0.26, blue: 0.18)
    static let ink = Color(red: 0.12, green: 0.12, blue: 0.14)

    static func color(forScore score: Int) -> Color {
        switch score {
        case 85...: return Color(red: 0.13, green: 0.60, blue: 0.36)
        case 70..<85: return Color(red: 0.45, green: 0.66, blue: 0.20)
        case 50..<70: return Color(red: 0.92, green: 0.62, blue: 0.13)
        default: return Color(red: 0.80, green: 0.24, blue: 0.20)
        }
    }
}
