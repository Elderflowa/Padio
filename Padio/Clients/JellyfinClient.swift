import Foundation

enum JellyfinClient {
    private struct AuthResponse: Decodable {
        struct User: Decodable { let Id: String }
        let AccessToken: String
        let User: User
    }
    private struct ItemsResponse: Decodable { let Items: [Item]? }
    private struct Item: Decodable {
        let Id: String
        let Name: String?
        let kind: String?
        let Overview: String?
        let ProductionYear: Int?
        let CommunityRating: Double?
        let IndexNumber: Int?
        let ParentIndexNumber: Int?
        let SeriesId: String?
        let SeriesName: String?

        enum CodingKeys: String, CodingKey {
            case Id, Name, kind = "Type", Overview, ProductionYear, CommunityRating
            case IndexNumber, ParentIndexNumber, SeriesId, SeriesName
        }
    }

    private static var settings: Settings { Settings.shared }

    private static var base: String {
        var url = settings.jellyfinURL.trimmingCharacters(in: .whitespaces)
        if !url.contains("://") { url = "http://" + url }
        while url.hasSuffix("/") { url.removeLast() }
        return url
    }

    private static let authHeader =
        "MediaBrowser Client=\"Padio\", Device=\"iPhone\", DeviceId=\"padio-ios\", Version=\"0.1.0\""

    private static func makeRequest(_ path: String, method: String = "GET", body: Data? = nil) -> URLRequest? {
        guard let url = URL(string: base + path) else { return nil }
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.timeoutInterval = 25
        let header = authHeader + (settings.jellyfinToken.isEmpty ? "" : ", Token=\"\(settings.jellyfinToken)\"")
        request.setValue(header, forHTTPHeaderField: "X-Emby-Authorization")
        request.setValue(header, forHTTPHeaderField: "Authorization")
        if let body {
            request.httpBody = body
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        return request
    }

    private static func get<T: Decodable>(_ type: T.Type, _ path: String) async -> T? {
        guard let request = makeRequest(path),
              let (data, _) = try? await URLSession.shared.data(for: request) else { return nil }
        return try? JSONDecoder().decode(T.self, from: data)
    }

    /// Signs in with the saved username/password. Returns an error message, or nil on success.
    static func signIn() async -> String? {
        let user = settings.jellyfinUser.trimmingCharacters(in: .whitespacesAndNewlines)
        let password = settings.jellyfinPassword
        let body = try? JSONSerialization.data(withJSONObject: ["Username": user, "Pw": password])
        guard let request = makeRequest("/Users/AuthenticateByName", method: "POST", body: body) else {
            return "Bad server address: \(base)"
        }
        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            guard status == 200 else {
                let text = String(data: data, encoding: .utf8)?.prefix(120) ?? ""
                return "HTTP \(status) from \(base) \(text)"
            }
            let auth = try JSONDecoder().decode(AuthResponse.self, from: data)
            settings.jellyfinToken = auth.AccessToken
            settings.jellyfinUserId = auth.User.Id
            return nil
        } catch {
            return "\(base): \(error.localizedDescription)"
        }
    }

    private static func ensureSignedIn() async -> Bool {
        if !settings.jellyfinToken.isEmpty && !settings.jellyfinUserId.isEmpty { return true }
        return await signIn() == nil
    }

    private static func media(_ item: Item) -> MediaItem {
        let isEpisode = item.kind == "Episode"
        let type = (item.kind == "Series" || item.kind == "Season") ? "series" : "movie"
        let imageId = isEpisode ? (item.SeriesId ?? item.Id) : item.Id
        func image(_ kind: String, _ height: Int) -> URL? {
            URL(string: "\(base)/Items/\(imageId)/Images/\(kind)?fillHeight=\(height)&quality=90")
        }
        return MediaItem(
            id: item.Id,
            source: .jellyfin,
            type: type,
            name: isEpisode ? (item.SeriesName ?? item.Name ?? "") : (item.Name ?? ""),
            poster: image("Primary", 600),
            background: image("Backdrop", 1080) ?? image("Primary", 1080),
            overview: item.Overview,
            year: item.ProductionYear.map(String.init),
            rating: item.CommunityRating.map { String(format: "%.1f", $0) }
        )
    }

    /// Continue watching plus the latest items of every library.
    static func homeRows() async -> [HomeRow] {
        guard settings.jellyfinConfigured, await ensureSignedIn() else { return [] }
        let user = settings.jellyfinUserId
        var rows: [HomeRow] = []
        if let resume = await get(ItemsResponse.self, "/Users/\(user)/Items/Resume?Limit=16&MediaTypes=Video&Fields=Overview"),
           let items = resume.Items, !items.isEmpty {
            rows.append(HomeRow(id: "jf-resume", title: "Jellyfin · Continue watching", items: items.map(media)))
        }
        if let views = await get(ItemsResponse.self, "/Users/\(user)/Views"), let libraries = views.Items {
            for library in libraries {
                guard let latest = await get([Item].self, "/Users/\(user)/Items/Latest?ParentId=\(library.Id)&Limit=20&Fields=Overview"),
                      !latest.isEmpty else { continue }
                rows.append(HomeRow(id: "jf-\(library.Id)", title: "Jellyfin · \(library.Name ?? "Library")", items: latest.map(media)))
            }
        }
        return rows
    }

    static func episodes(seriesId: String) async -> [Episode] {
        guard await ensureSignedIn() else { return [] }
        let user = settings.jellyfinUserId
        guard let response = await get(ItemsResponse.self, "/Shows/\(seriesId)/Episodes?userId=\(user)&Fields=Overview"),
              let items = response.Items else { return [] }
        return items.map {
            Episode(
                id: $0.Id,
                season: $0.ParentIndexNumber ?? 1,
                number: $0.IndexNumber ?? 0,
                title: $0.Name ?? "Episode",
                overview: $0.Overview
            )
        }
    }

    static func playURL(itemId: String) -> URL? {
        URL(string: "\(base)/Videos/\(itemId)/stream?static=true&MediaSourceId=\(itemId)&api_key=\(settings.jellyfinToken)")
    }
}
