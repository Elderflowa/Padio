import Foundation

/// Cinemeta for catalogs/metadata, Torrentio (with the Torbox key) for streams.
enum StremioClient {
    private static let cinemeta = "https://v3-cinemeta.strem.io"
    private static let torrentio = "https://torrentio.strem.fun"

    private struct CatalogResponse: Decodable { let metas: [Meta]? }
    private struct MetaResponse: Decodable { let meta: Meta? }
    private struct StreamResponse: Decodable { let streams: [Stream]? }

    private struct Meta: Decodable {
        let id: String
        let type: String?
        let name: String?
        let poster: String?
        let background: String?
        let description: String?
        let releaseInfo: String?
        let imdbRating: String?
        let videos: [Video]?
    }

    private struct Video: Decodable {
        let id: String?
        let season: Int?
        let episode: Int?
        let number: Int?
        let title: String?
        let name: String?
        let overview: String?
    }

    private struct Stream: Decodable {
        let name: String?
        let title: String?
        let description: String?
        let url: String?
    }

    private static func fetch<T: Decodable>(_ type: T.Type, _ urlString: String) async throws -> T {
        guard let url = URL(string: urlString) else { throw URLError(.badURL) }
        var request = URLRequest(url: url)
        request.timeoutInterval = 25
        let (data, _) = try await URLSession.shared.data(for: request)
        return try JSONDecoder().decode(T.self, from: data)
    }

    private static func item(_ m: Meta, fallbackType: String) -> MediaItem {
        MediaItem(
            id: m.id,
            source: .stremio,
            type: m.type ?? fallbackType,
            name: m.name ?? m.id,
            poster: m.poster.flatMap(URL.init(string:)),
            background: (m.background ?? m.poster).flatMap(URL.init(string:)),
            overview: m.description,
            year: m.releaseInfo,
            rating: m.imdbRating
        )
    }

    static func catalog(type: String, id: String) async -> [MediaItem] {
        guard let response = try? await fetch(CatalogResponse.self, "\(cinemeta)/catalog/\(type)/\(id).json") else { return [] }
        return (response.metas ?? []).map { item($0, fallbackType: type) }
    }

    static func details(for media: MediaItem) async -> (MediaItem, [Episode]) {
        guard let response = try? await fetch(MetaResponse.self, "\(cinemeta)/meta/\(media.type)/\(media.id).json"),
              let meta = response.meta else { return (media, []) }
        var updated = item(meta, fallbackType: media.type)
        if updated.poster == nil { updated.poster = media.poster }
        let episodes: [Episode] = (meta.videos ?? []).compactMap { video in
            guard let id = video.id, let season = video.season, let number = video.episode ?? video.number else { return nil }
            return Episode(
                id: id,
                season: season,
                number: number,
                title: video.title ?? video.name ?? "Episode \(number)",
                overview: video.overview
            )
        }
        return (updated, episodes.sorted { ($0.season, $0.number) < ($1.season, $1.number) })
    }

    static func streams(type: String, videoId: String, torboxKey: String) async -> [StreamOption] {
        let config = torboxKey.isEmpty ? "sort=qualitysize" : "sort=qualitysize|torbox=\(torboxKey)"
        let encodedId = videoId.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? videoId
        guard let response = try? await fetch(StreamResponse.self, "\(torrentio)/\(config)/stream/\(type)/\(encodedId).json") else { return [] }
        return (response.streams ?? []).compactMap { stream in
            guard let urlString = stream.url, let url = URL(string: urlString) else { return nil }
            let head = (stream.name ?? "Stream").replacingOccurrences(of: "\n", with: " · ")
            let detail = stream.title ?? stream.description ?? ""
            return StreamOption(title: head, detail: detail, url: url)
        }
    }
}
