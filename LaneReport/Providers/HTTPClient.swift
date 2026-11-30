import Foundation

enum APIError: LocalizedError {
    case http(Int, String?)
    case badURL(String)
    case notAuthenticated
    case decoding(String)

    var errorDescription: String? {
        switch self {
        case .http(let code, let msg): "HTTP \(code)\(msg.map { ": \($0)" } ?? "")"
        case .badURL(let url): "Bad URL: \(url)"
        case .notAuthenticated: "Missing credentials"
        case .decoding(let msg): "Decode error: \(msg)"
        }
    }
}

/// Thin async URLSession wrapper shared by all providers.
struct HTTPClient {
    private let session: URLSession

    init(session: URLSession = .shared) {
        self.session = session
    }

    /// GET `url`, decode `T` from JSON. Throws `APIError.http` on non-2xx.
    func get<T: Decodable>(
        _ url: URL,
        headers: [String: String] = [:],
        decoder: JSONDecoder = APIClientDefaults.decoder
    ) async throws -> T {
        var request = URLRequest(url: url, timeoutInterval: 30)
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("LaneReport/0.1", forHTTPHeaderField: "User-Agent")
        for (k, v) in headers { request.setValue(v, forHTTPHeaderField: k) }

        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw APIError.decoding("non-HTTP response")
        }
        guard (200..<300).contains(http.statusCode) else {
            let body = String(data: data.prefix(400), encoding: .utf8)
            throw APIError.http(http.statusCode, body)
        }
        do {
            return try decoder.decode(T.self, from: data)
        } catch {
            throw APIError.decoding("\(error)")
        }
    }
}

enum APIClientDefaults {
    static let decoder: JSONDecoder = {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .custom { decoder in
            let container = try decoder.singleValueContainer()
            let raw = try container.decode(String.self)
            if let date = ISO8601Parser.parse(raw) { return date }
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "Bad date: \(raw)")
        }
        return d
    }()

    static func url(_ base: String, _ path: String, query: [String: String] = [:]) throws -> URL {
        guard var comps = URLComponents(string: base + path) else {
            throw APIError.badURL(base + path)
        }
        if !query.isEmpty {
            comps.queryItems = query.map { URLQueryItem(name: $0.key, value: $0.value) }
        }
        guard let url = comps.url else { throw APIError.badURL(base + path) }
        return url
    }
}

/// ISO-8601 with optional fractional seconds (both forms appear in these APIs).
enum ISO8601Parser {
    // Configured once, read-only afterwards — safe to share across tasks.
    nonisolated(unsafe) private static let withFrac: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()
    nonisolated(unsafe) private static let plain = ISO8601DateFormatter()

    static func parse(_ raw: String) -> Date? {
        withFrac.date(from: raw) ?? plain.date(from: raw)
    }
}
