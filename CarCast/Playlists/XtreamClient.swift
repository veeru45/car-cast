import Foundation

/// Minimal Xtream Codes API client (live TV, movies, series).
/// Server details come from the user; nothing is bundled or hard-coded.
struct XtreamClient {
    struct Account: Codable, Equatable {
        var host: String      // e.g. https://example.com:8080
        var username: String
        var password: String
    }

    struct Category: Codable, Identifiable {
        var categoryId: String
        var categoryName: String
        var id: String { categoryId }

        enum CodingKeys: String, CodingKey {
            case categoryId = "category_id"
            case categoryName = "category_name"
        }
    }

    struct Stream: Codable, Identifiable {
        var streamId: Int
        var name: String
        var streamIcon: String?
        var id: Int { streamId }

        enum CodingKeys: String, CodingKey {
            case streamId = "stream_id"
            case name
            case streamIcon = "stream_icon"
        }
    }

    let account: Account

    private func apiURL(action: String, extra: [String: String] = [:]) -> URL? {
        var components = URLComponents(string: account.host.trimmingCharacters(in: CharacterSet(charactersIn: "/")))
        components?.path = "/player_api.php"
        var query: [URLQueryItem] = [
            URLQueryItem(name: "username", value: account.username),
            URLQueryItem(name: "password", value: account.password),
            URLQueryItem(name: "action", value: action),
        ]
        query += extra.map { URLQueryItem(name: $0.key, value: $0.value) }
        components?.queryItems = query
        return components?.url
    }

    func liveCategories() async throws -> [Category] {
        try await get(action: "get_live_categories")
    }

    func liveStreams(categoryId: String) async throws -> [Stream] {
        try await get(action: "get_live_streams", extra: ["category_id": categoryId])
    }

    func vodStreams(categoryId: String) async throws -> [Stream] {
        try await get(action: "get_vod_streams", extra: ["category_id": categoryId])
    }

    func liveStreamURL(streamId: Int) -> URL? {
        URL(string: "\(account.host)/live/\(account.username)/\(account.password)/\(streamId).ts")
    }

    func movieStreamURL(streamId: Int, containerExtension: String = "mp4") -> URL? {
        URL(string: "\(account.host)/movie/\(account.username)/\(account.password)/\(streamId).\(containerExtension)")
    }

    private func get<T: Decodable>(action: String, extra: [String: String] = [:]) async throws -> T {
        guard let url = apiURL(action: action, extra: extra) else {
            throw URLError(.badURL)
        }
        let (data, _) = try await URLSession.shared.data(from: url)
        return try JSONDecoder().decode(T.self, from: data)
    }
}
