import Foundation

struct AddonManifest: Decodable {
    struct Resource: Decodable {
        let name: String
        let types: [String]?
        let idPrefixes: [String]?

        private enum Keys: String, CodingKey { case name, types, idPrefixes }

        init(from decoder: Decoder) throws {
            if let single = try? decoder.singleValueContainer().decode(String.self) {
                name = single; types = nil; idPrefixes = nil
            } else {
                let c = try decoder.container(keyedBy: Keys.self)
                name = try c.decode(String.self, forKey: .name)
                types = try c.decodeIfPresent([String].self, forKey: .types)
                idPrefixes = try c.decodeIfPresent([String].self, forKey: .idPrefixes)
            }
        }
    }
    struct Extra: Decodable { let name: String; let isRequired: Bool? }
    struct Catalog: Decodable {
        let type: String
        let id: String
        let name: String?
        let extra: [Extra]?
        var requiresExtra: Bool { (extra ?? []).contains { $0.isRequired == true } }
        var supportsSearch: Bool { (extra ?? []).contains { $0.name == "search" } }
    }

    let name: String?
    let types: [String]?
    let idPrefixes: [String]?
    let resources: [Resource]?
    let catalogs: [Catalog]?

    func supports(_ resource: String, type: String, id: String) -> Bool {
        guard let entry = resources?.first(where: { $0.name == resource }) else { return false }
        let types = entry.types ?? self.types ?? []
        guard types.contains(type) else { return false }
        let prefixes = entry.idPrefixes ?? idPrefixes ?? []
        return prefixes.isEmpty || prefixes.contains { id.hasPrefix($0) }
    }
}

/// Generic Stremio addon protocol client.
enum AddonClient {
    private static var cache: [String: AddonManifest] = [:]

    private struct CatalogResponse: Decodable { let metas: [Meta]? }
    private struct MetaResponse: Decodable { let meta: Meta? }
    private struct StreamResponse: Decodable { let streams: [Stream]? }

    fileprivate struct Meta: Decodable {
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

    fileprivate struct Video: Decodable {
        let id: String?
        let season: Int?
        let episode: Int?
        let number: Int?
        let title: String?
        let name: String?
        let overview: String?
    }

    fileprivate struct Stream: Decodable {
        let name: String?
        let title: String?
        let description: String?
        let url: String?
    }

    /// Base URL for resource requests. Torrentio gets the Torbox key in its path.
    static func base(_ addon: Addon) -> String {
        var url = addon.url
        if url.hasSuffix("/manifest.json") { url.removeLast("/manifest.json".count) }
        if let parsed = URL(string: url), parsed.host?.contains("torrentio.strem.fun") == true,
           parsed.path.isEmpty || parsed.path == "/" {
            let key = Settings.shared.torboxKey
            let config = key.isEmpty ? "sort=qualitysize" : "sort=qualitysize|torbox=\(key)"
            return "\(parsed.scheme ?? "https")://\(parsed.host ?? "")/\(config)"
        }
        return url
    }

    static func manifest(for addon: Addon) async -> AddonManifest? {
        if let cached = cache[addon.url] { return cached }
        guard let url = URL(string: addon.url) else { return nil }
        var request = URLRequest(url: url)
        request.timeoutInterval = 20
        guard let (data, _) = try? await URLSession.shared.data(for: request),
              let manifest = try? JSONDecoder().decode(AddonManifest.self, from: data) else { return nil }
        cache[addon.url] = manifest
        return manifest
    }

    private static func fetch<T: Decodable>(_ type: T.Type, _ urlString: String) async -> T? {
        guard let url = URL(string: urlString) else { return nil }
        var request = URLRequest(url: url)
        request.timeoutInterval = 25
        guard let (data, _) = try? await URLSession.shared.data(for: request) else { return nil }
        return try? JSONDecoder().decode(T.self, from: data)
    }

    fileprivate static func item(_ m: Meta, fallbackType: String) -> MediaItem {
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

    private static func typeLabel(_ type: String) -> String {
        switch type {
        case "movie": return "Movies"
        case "series": return "Series"
        default: return type.capitalized
        }
    }

    private static var enabled: [Addon] { AddonStore.shared.addons.filter { $0.enabled } }

    /// One row per catalog of every enabled addon, in addon order.
    static func catalogRows() async -> [HomeRow] {
        var results: [(Int, HomeRow)] = []
        var order = 0
        await withTaskGroup(of: (Int, HomeRow?).self) { group in
            for addon in enabled {
                guard let manifest = await manifest(for: addon) else { continue }
                for catalog in manifest.catalogs ?? [] where !catalog.requiresExtra && !catalog.supportsSearchOnly {
                    let position = order
                    order += 1
                    group.addTask {
                        let response = await fetch(CatalogResponse.self, "\(base(addon))/catalog/\(catalog.type)/\(catalog.id).json")
                        let items = (response?.metas ?? []).map { item($0, fallbackType: catalog.type) }
                        guard !items.isEmpty else { return (position, nil) }
                        let title = "\(catalog.name ?? catalog.id) · \(typeLabel(catalog.type))"
                        return (position, HomeRow(id: "addon:\(addon.url):\(catalog.type):\(catalog.id)", title: title, items: items))
                    }
                }
            }
            for await (position, row) in group { if let row { results.append((position, row)) } }
        }
        return results.sorted { $0.0 < $1.0 }.map { $0.1 }
    }

    /// Padio's own catalogs (from Cinemeta, no account or key needed), so Home is never empty.
    private static let cinemeta = "https://v3-cinemeta.strem.io"

    static func builtinRows() async -> [HomeRow] {
        let year = Calendar.current.component(.year, from: Date())
        // (id, title, type, path under /catalog/<type>/, keep first N)
        let defs: [(String, String, String, String, Int?)] = [
            ("top10movies", "Top 10 Movies Today", "movie", "top", 10),
            ("top10series", "Top 10 Shows Today", "series", "top", 10),
            ("newmovies", "New Movies", "movie", "year/genre=\(year)", nil),
            ("newseries", "New Shows", "series", "year/genre=\(year)", nil),
            ("popmovies", "Popular Movies", "movie", "top", nil),
            ("popseries", "Popular Shows", "series", "top", nil),
            ("ratedmovies", "Top Rated Movies", "movie", "imdbRating", nil),
            ("ratedseries", "Top Rated Shows", "series", "imdbRating", nil),
            ("animated", "Animated Adventures", "movie", "top/genre=Animation", nil),
            ("comedy", "Laugh Out Loud", "movie", "top/genre=Comedy", nil),
            ("scifi", "Sci-Fi & Fantasy", "movie", "top/genre=Sci-Fi", nil),
            ("crime", "Crime & Thrillers", "movie", "top/genre=Crime", nil),
            ("docs", "Documentaries", "movie", "top/genre=Documentary", nil),
        ]
        var results: [(Int, HomeRow)] = []
        await withTaskGroup(of: (Int, HomeRow?).self) { group in
            for (position, def) in defs.enumerated() {
                group.addTask {
                    let response = await fetch(CatalogResponse.self, "\(cinemeta)/catalog/\(def.2)/\(def.3).json")
                    var items = (response?.metas ?? []).map { item($0, fallbackType: def.2) }
                    if let limit = def.4 { items = Array(items.prefix(limit)) }
                    guard !items.isEmpty else { return (position, nil) }
                    return (position, HomeRow(id: "builtin:\(def.0)", title: def.1, items: items))
                }
            }
            for await (position, row) in group { if let row { results.append((position, row)) } }
        }
        var rows = results.sorted { $0.0 < $1.0 }.map { $0.1 }
        // Franchise collections sit right after the Top 10 rows.
        let at = min(2, rows.count)
        rows.insert(contentsOf: collectionRows(), at: at)
        return rows
    }

    /// Hand-picked franchises, in watch order. Artwork comes from Metahub by IMDb id.
    private static func collectionRows() -> [HomeRow] {
        let collections: [(String, String, [(String, String, String)])] = [
            ("starwars", "Star Wars Collection", [
                ("tt0120915", "Episode I · The Phantom Menace", "1999"), ("tt0121765", "Episode II · Attack of the Clones", "2002"),
                ("tt0121766", "Episode III · Revenge of the Sith", "2005"), ("tt3778644", "Solo: A Star Wars Story", "2018"),
                ("tt3748528", "Rogue One", "2016"), ("tt0076759", "Episode IV · A New Hope", "1977"),
                ("tt0080684", "Episode V · The Empire Strikes Back", "1980"), ("tt0086190", "Episode VI · Return of the Jedi", "1983"),
                ("tt2488496", "Episode VII · The Force Awakens", "2015"), ("tt2527336", "Episode VIII · The Last Jedi", "2017"),
                ("tt2527338", "Episode IX · The Rise of Skywalker", "2019")]),
            ("mcu", "Marvel Cinematic Universe", [
                ("tt0371746", "Iron Man", "2008"), ("tt0800080", "The Incredible Hulk", "2008"), ("tt1228705", "Iron Man 2", "2010"),
                ("tt0800369", "Thor", "2011"), ("tt0458339", "Captain America: The First Avenger", "2011"), ("tt0848228", "The Avengers", "2012"),
                ("tt1300854", "Iron Man 3", "2013"), ("tt1981115", "Thor: The Dark World", "2013"), ("tt1843866", "Captain America: The Winter Soldier", "2014"),
                ("tt2015381", "Guardians of the Galaxy", "2014"), ("tt2395427", "Avengers: Age of Ultron", "2015"), ("tt0478970", "Ant-Man", "2015"),
                ("tt3498820", "Captain America: Civil War", "2016"), ("tt1211837", "Doctor Strange", "2016"), ("tt3896198", "Guardians of the Galaxy Vol. 2", "2017"),
                ("tt2250912", "Spider-Man: Homecoming", "2017"), ("tt3501632", "Thor: Ragnarok", "2017"), ("tt1825683", "Black Panther", "2018"),
                ("tt4154756", "Avengers: Infinity War", "2018"), ("tt5095030", "Ant-Man and the Wasp", "2018"), ("tt4154664", "Captain Marvel", "2019"),
                ("tt4154796", "Avengers: Endgame", "2019"), ("tt6320628", "Spider-Man: Far From Home", "2019")]),
            ("lotr", "Middle-earth Collection", [
                ("tt0120737", "The Fellowship of the Ring", "2001"), ("tt0167261", "The Two Towers", "2002"), ("tt0167260", "The Return of the King", "2003"),
                ("tt0903624", "The Hobbit: An Unexpected Journey", "2012"), ("tt1170358", "The Hobbit: The Desolation of Smaug", "2013"),
                ("tt2310332", "The Hobbit: The Battle of the Five Armies", "2014")]),
            ("hp", "Harry Potter Collection", [
                ("tt0241527", "Philosopher's Stone", "2001"), ("tt0295297", "Chamber of Secrets", "2002"), ("tt0304141", "Prisoner of Azkaban", "2004"),
                ("tt0330373", "Goblet of Fire", "2005"), ("tt0373889", "Order of the Phoenix", "2007"), ("tt0417741", "Half-Blood Prince", "2009"),
                ("tt0926084", "Deathly Hallows: Part 1", "2010"), ("tt1201607", "Deathly Hallows: Part 2", "2011")]),
            ("matrix", "The Matrix Collection", [
                ("tt0133093", "The Matrix", "1999"), ("tt0234215", "The Matrix Reloaded", "2003"),
                ("tt0242653", "The Matrix Revolutions", "2003"), ("tt10838180", "The Matrix Resurrections", "2021")]),
        ]
        return collections.map { id, title, films in
            HomeRow(id: "builtin:col:\(id)", title: title, items: films.map { imdb, name, year in
                MediaItem(id: imdb, source: .stremio, type: "movie", name: name,
                          poster: URL(string: "https://images.metahub.space/poster/medium/\(imdb)/img"),
                          background: URL(string: "https://images.metahub.space/background/medium/\(imdb)/img"),
                          overview: nil, year: year, rating: nil, resumeEpisode: nil, resumeSeconds: nil)
            })
        }
    }

    static func search(_ query: String) async -> [MediaItem] {
        let term = query.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? query
        var found: [MediaItem] = []
        await withTaskGroup(of: [MediaItem].self) { group in
            for addon in enabled {
                guard let manifest = await manifest(for: addon) else { continue }
                for catalog in manifest.catalogs ?? [] where catalog.supportsSearch {
                    group.addTask {
                        let response = await fetch(CatalogResponse.self, "\(base(addon))/catalog/\(catalog.type)/\(catalog.id)/search=\(term).json")
                        return (response?.metas ?? []).map { item($0, fallbackType: catalog.type) }
                    }
                }
            }
            for await items in group { found += items }
        }
        var seen = Set<String>()
        return found.filter { seen.insert($0.id).inserted }
    }

    /// Just the display name from the first addon that serves meta for this item.
    static func metaName(type: String, id: String) async -> String? {
        for addon in enabled {
            guard let manifest = await manifest(for: addon), manifest.supports("meta", type: type, id: id),
                  let response = await fetch(MetaResponse.self, "\(base(addon))/meta/\(type)/\(id).json"),
                  let name = response.meta?.name, !name.isEmpty else { continue }
            return name
        }
        return nil
    }

    static func details(for media: MediaItem) async -> (MediaItem, [Episode]) {
        for addon in enabled {
            guard let manifest = await manifest(for: addon), manifest.supports("meta", type: media.type, id: media.id),
                  let response = await fetch(MetaResponse.self, "\(base(addon))/meta/\(media.type)/\(media.id).json"),
                  let meta = response.meta else { continue }
            var updated = item(meta, fallbackType: media.type)
            if updated.poster == nil { updated.poster = media.poster }
            let episodes: [Episode] = (meta.videos ?? []).compactMap { video in
                guard let id = video.id, let season = video.season, let number = video.episode ?? video.number else { return nil }
                return Episode(id: id, season: season, number: number,
                               title: video.title ?? video.name ?? "Episode \(number)", overview: video.overview)
            }
            return (updated, episodes.sorted { ($0.season, $0.number) < ($1.season, $1.number) })
        }
        return (media, [])
    }

    private struct SubtitleResponse: Decodable {
        struct Entry: Decodable { let id: String?; let url: String?; let lang: String? }
        let subtitles: [Entry]?
    }

    /// Subtitles from every enabled addon that offers the `subtitles` resource (e.g. OpenSubtitles).
    static func subtitles(type: String, videoId: String) async -> [SubtitleOption] {
        let encodedId = videoId.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? videoId
        var buckets: [(Int, [SubtitleOption])] = []
        await withTaskGroup(of: (Int, [SubtitleOption]).self) { group in
            for (index, addon) in enabled.enumerated() {
                group.addTask {
                    guard let manifest = await manifest(for: addon),
                          manifest.supports("subtitles", type: type, id: videoId),
                          let response = await fetch(SubtitleResponse.self, "\(base(addon))/subtitles/\(type)/\(encodedId).json")
                    else { return (index, []) }
                    let options: [SubtitleOption] = (response.subtitles ?? []).enumerated().compactMap { n, entry in
                        guard let urlString = entry.url, let url = URL(string: urlString) else { return nil }
                        return SubtitleOption(id: "\(addon.url)#\(entry.id ?? String(n))", lang: entry.lang ?? "und", label: addon.name, url: url)
                    }
                    return (index, options)
                }
            }
            for await bucket in group { buckets.append(bucket) }
        }
        return buckets.sorted { $0.0 < $1.0 }.flatMap { $0.1 }
    }

    static func streams(type: String, videoId: String) async -> [StreamOption] {
        let encodedId = videoId.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? videoId
        var buckets: [(Int, [StreamOption])] = []
        await withTaskGroup(of: (Int, [StreamOption]).self) { group in
            for (index, addon) in enabled.enumerated() {
                group.addTask {
                    guard let manifest = await manifest(for: addon),
                          manifest.supports("stream", type: type, id: videoId),
                          let response = await fetch(StreamResponse.self, "\(base(addon))/stream/\(type)/\(encodedId).json")
                    else { return (index, []) }
                    let options: [StreamOption] = (response.streams ?? []).compactMap { stream in
                        guard let urlString = stream.url, let url = URL(string: urlString) else { return nil }
                        let head = (stream.name ?? "Stream").replacingOccurrences(of: "\n", with: " · ")
                        return StreamOption(title: "\(addon.name) · \(head)", detail: stream.title ?? stream.description ?? "", url: url)
                    }
                    return (index, options)
                }
            }
            for await bucket in group { buckets.append(bucket) }
        }
        return buckets.sorted { $0.0 < $1.0 }.flatMap { $0.1 }
    }
}

private extension AddonManifest.Catalog {
    /// Catalogs whose only purpose is search are skipped for the home rows.
    var supportsSearchOnly: Bool { (extra ?? []).contains { $0.name == "search" && $0.isRequired == true } }
}
