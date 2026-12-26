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
        let userData: Progress?

        struct Progress: Decodable { let PlaybackPositionTicks: Int64? }

        enum CodingKeys: String, CodingKey {
            case Id, Name, kind = "Type", Overview, ProductionYear, CommunityRating
            case IndexNumber, ParentIndexNumber, SeriesId, SeriesName
            case userData = "UserData"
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

    private static func media(_ item: Item, resume: Bool = false) -> MediaItem {
        let isEpisode = item.kind == "Episode"
        let seriesId = (isEpisode || item.kind == "Season") ? item.SeriesId : nil
        let id = seriesId ?? item.Id
        let isSeries = item.kind == "Series" || seriesId != nil
        func image(_ kind: String, _ height: Int) -> URL? {
            URL(string: "\(base)/Items/\(id)/Images/\(kind)?fillHeight=\(height)&quality=90")
        }
        var result = MediaItem(
            id: id,
            source: .jellyfin,
            type: isSeries ? "series" : "movie",
            name: seriesId != nil ? (item.SeriesName ?? item.Name ?? "") : (item.Name ?? ""),
            poster: image("Primary", 600),
            background: image("Backdrop", 1080) ?? image("Primary", 1080),
            overview: isEpisode ? nil : item.Overview,
            year: item.ProductionYear.map(String.init),
            rating: item.CommunityRating.map { String(format: "%.1f", $0) }
        )
        if resume {
            if isEpisode {
                result.resumeEpisode = Episode(
                    id: item.Id,
                    season: item.ParentIndexNumber ?? 1,
                    number: item.IndexNumber ?? 0,
                    title: item.Name ?? "Episode",
                    overview: item.Overview
                )
            }
            if let ticks = item.userData?.PlaybackPositionTicks, ticks > 0 {
                result.resumeSeconds = Double(ticks) / 10_000_000
            }
        }
        return result
    }

    private static func unique(_ items: [MediaItem]) -> [MediaItem] {
        var seen = Set<String>()
        return items.filter { seen.insert($0.id).inserted }
    }

    /// Full details (overview etc.) for one item, used when the list entry had none.
    static func details(id: String) async -> MediaItem? {
        guard await ensureSignedIn() else { return nil }
        guard let item = await get(Item.self, "/Users/\(settings.jellyfinUserId)/Items/\(id)") else { return nil }
        return media(item)
    }

    static func search(_ query: String) async -> [MediaItem] {
        guard settings.jellyfinConfigured, await ensureSignedIn() else { return [] }
        let term = query.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? query
        let path = "/Users/\(settings.jellyfinUserId)/Items?SearchTerm=\(term)&Recursive=true&IncludeItemTypes=Movie,Series&Limit=30&Fields=Overview"
        guard let response = await get(ItemsResponse.self, path), let items = response.Items else { return [] }
        return unique(items.map { media($0) })
    }

    static func reportStopped(itemId: String, seconds: Double) async {
        guard settings.jellyfinConfigured, !settings.jellyfinToken.isEmpty else { return }
        let body = try? JSONSerialization.data(withJSONObject: [
            "ItemId": itemId, "PositionTicks": Int64(max(seconds, 0) * 10_000_000),
        ])
        guard let request = makeRequest("/Sessions/Playing/Stopped", method: "POST", body: body) else { return }
        _ = try? await URLSession.shared.data(for: request)
    }

    /// Continue watching plus the latest items of every library.
    static func homeRows() async -> [HomeRow] {
        guard settings.jellyfinConfigured, await ensureSignedIn() else { return [] }
        let user = settings.jellyfinUserId
        var rows: [HomeRow] = []
        if let resume = await get(ItemsResponse.self, "/Users/\(user)/Items/Resume?Limit=16&MediaTypes=Video&Fields=Overview"),
           let items = resume.Items, !items.isEmpty {
            rows.append(HomeRow(id: "jf-resume", title: "Jellyfin · Continue watching", items: unique(items.map { media($0, resume: true) })))
        }
        if let views = await get(ItemsResponse.self, "/Users/\(user)/Views"), let libraries = views.Items {
            for library in libraries {
                guard let latest = await get([Item].self, "/Users/\(user)/Items/Latest?ParentId=\(library.Id)&Limit=20&Fields=Overview"),
                      !latest.isEmpty else { continue }
                rows.append(HomeRow(id: "jf-\(library.Id)", title: "Jellyfin · \(library.Name ?? "Library")", items: unique(latest.map { media($0) })))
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

    /// Text subtitle streams of an item as WebVTT URLs.
    static func subtitleOptions(itemId: String) async -> [SubtitleOption] {
        guard await ensureSignedIn(),
              let request = makeRequest("/Users/\(settings.jellyfinUserId)/Items/\(itemId)"),
              let (data, _) = try? await URLSession.shared.data(for: request),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let sources = json["MediaSources"] as? [[String: Any]],
              let streams = sources.first?["MediaStreams"] as? [[String: Any]] else { return [] }
        let sourceId = (sources.first?["Id"] as? String) ?? itemId
        return streams.compactMap { stream in
            guard stream["Type"] as? String == "Subtitle", stream["IsTextSubtitleStream"] as? Bool == true,
                  let index = stream["Index"] as? Int,
                  let url = URL(string: "\(base)/Videos/\(itemId)/\(sourceId)/Subtitles/\(index)/0/Stream.vtt?api_key=\(settings.jellyfinToken)") else { return nil }
            return SubtitleOption(id: "jf:\(itemId):\(index)", lang: (stream["Language"] as? String) ?? "und",
                                  label: (stream["DisplayTitle"] as? String) ?? "Jellyfin", url: url)
        }
    }

    /// H.264/AAC HLS transcode that a Chromecast can play.
    static func castURL(itemId: String) -> URL? {
        URL(string: "\(base)/Videos/\(itemId)/master.m3u8?MediaSourceId=\(itemId)&VideoCodec=h264&AudioCodec=aac&SegmentContainer=ts&TranscodingMaxAudioChannels=2&MaxStreamingBitrate=20000000&api_key=\(settings.jellyfinToken)")
    }

    static func playURL(itemId: String) -> URL? {
        URL(string: "\(base)/Videos/\(itemId)/stream?static=true&MediaSourceId=\(itemId)&api_key=\(settings.jellyfinToken)")
    }
}
