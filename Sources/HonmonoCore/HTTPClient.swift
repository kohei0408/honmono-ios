import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

public protocol HTTPClient: Sendable {
    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse)
}

public enum HonmonoError: LocalizedError, Equatable {
    case missingAPIKey(String)
    case http(status: Int, body: String)
    case decoding(String)
    case noResult

    public var errorDescription: String? {
        switch self {
        case .missingAPIKey(let name): return "\(name) API key is not set. Open Settings to add it."
        case .http(let status, let body): return "Request failed (HTTP \(status)): \(body.prefix(300))"
        case .decoding(let message): return "Could not read the response: \(message)"
        case .noResult: return "No results found."
        }
    }
}

public struct URLSessionHTTPClient: HTTPClient {
    public init() {}

    public func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let (data, response): (Data, URLResponse) = try await withCheckedThrowingContinuation { continuation in
            let task = URLSession.shared.dataTask(with: request) { data, response, error in
                if let error { continuation.resume(throwing: error); return }
                continuation.resume(returning: (data ?? Data(), response ?? URLResponse()))
            }
            task.resume()
        }
        guard let http = response as? HTTPURLResponse else { throw HonmonoError.http(status: -1, body: "No HTTP response") }
        guard (200..<300).contains(http.statusCode) else {
            throw HonmonoError.http(status: http.statusCode, body: String(data: data, encoding: .utf8) ?? "")
        }
        return (data, http)
    }
}

extension String {
    /// True when the string contains Hiragana, Katakana or CJK ideographs used in Japanese.
    var containsJapanese: Bool {
        unicodeScalars.contains { scalar in
            switch scalar.value {
            case 0x3040...0x309F, 0x30A0...0x30FF: return true   // Hiragana / Katakana
            default: return false
            }
        }
    }
}
