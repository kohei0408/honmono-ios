import Foundation
import Observation
import SwiftUI
import Security
import HonmonoCore

// MARK: - Keychain (API keys never go to UserDefaults)

enum KeychainStore {
    static let service = "app.honmono.apikeys"

    static func read(_ account: String) -> String {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var item: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess,
              let data = item as? Data else { return "" }
        return String(data: data, encoding: .utf8) ?? ""
    }

    static func write(_ value: String, for account: String) {
        let base: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
        SecItemDelete(base as CFDictionary)
        guard !value.isEmpty else { return }
        var add = base
        add[kSecValueData as String] = Data(value.utf8)
        add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
        SecItemAdd(add as CFDictionary, nil)
    }
}

// MARK: - Settings

@Observable
final class AppSettings {
    var googleKey: String { didSet { KeychainStore.write(googleKey, for: "google") } }
    var youtubeKey: String { didSet { KeychainStore.write(youtubeKey, for: "youtube") } }
    var anthropicKey: String { didSet { KeychainStore.write(anthropicKey, for: "anthropic") } }
    var claudeModel: String { didSet { UserDefaults.standard.set(claudeModel, forKey: "claudeModel") } }
    var language: OutputLanguage { didSet { UserDefaults.standard.set(language.rawValue, forKey: "language") } }

    init() {
        googleKey = KeychainStore.read("google")
        youtubeKey = KeychainStore.read("youtube")
        anthropicKey = KeychainStore.read("anthropic")
        claudeModel = UserDefaults.standard.string(forKey: "claudeModel") ?? "claude-sonnet-5-5"
        let stored = UserDefaults.standard.string(forKey: "language").flatMap(OutputLanguage.init(rawValue:))
        language = stored ?? AppSettings.deviceLanguage
    }

    /// Use the same Google key for YouTube when no separate key is set (both are Google Cloud keys).
    var effectiveYouTubeKey: String { youtubeKey.isEmpty ? googleKey : youtubeKey }

    var isConfigured: Bool { !googleKey.isEmpty && !anthropicKey.isEmpty }

    static var deviceLanguage: OutputLanguage {
        let code = Locale.preferredLanguages.first?.lowercased() ?? "en"
        if code.hasPrefix("ja") { return .japanese }
        if code.hasPrefix("zh-hant") || code.hasPrefix("zh-tw") || code.hasPrefix("zh-hk") { return .chineseTraditional }
        if code.hasPrefix("zh") { return .chineseSimplified }
        if code.hasPrefix("ko") { return .korean }
        if code.hasPrefix("fr") { return .french }
        if code.hasPrefix("es") { return .spanish }
        return .english
    }

    var placesClient: GooglePlacesClient { GooglePlacesClient(apiKey: googleKey) }

    func makeCoordinator() -> ResearchCoordinator {
        ResearchCoordinator(
            places: placesClient,
            youtube: YouTubeClient(apiKey: effectiveYouTubeKey),
            researcher: ClaudeResearchClient(apiKey: anthropicKey, model: claudeModel),
            language: language
        )
    }
}

// MARK: - History (saved evaluations as JSON in Application Support)

@Observable
final class HistoryStore {
    private(set) var evaluations: [Evaluation] = []

    private let url: URL = {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("evaluations.json")
    }()

    init() {
        if let data = try? Data(contentsOf: url),
           let saved = try? JSONDecoder().decode([Evaluation].self, from: data) {
            evaluations = saved
        }
    }

    func save(_ evaluation: Evaluation) {
        evaluations.removeAll { $0.restaurant.id == evaluation.restaurant.id }
        evaluations.insert(evaluation, at: 0)
        persist()
    }

    func latest(for placeID: String) -> Evaluation? {
        evaluations.first { $0.restaurant.id == placeID }
    }

    func delete(at offsets: IndexSet) {
        evaluations.remove(atOffsets: offsets)
        persist()
    }

    private func persist() {
        if let data = try? JSONEncoder().encode(evaluations) { try? data.write(to: url, options: .atomic) }
    }
}
