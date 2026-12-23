import Foundation

struct MediaItem: Identifiable, Hashable {
    enum Source: Hashable { case stremio, jellyfin }
    let id: String
    let source: Source
    /// "movie" or "series"
    let type: String
    var name: String
    var poster: URL?
    var background: URL?
    var overview: String?
    var year: String?
    var rating: String?
    /// Continue-watching: the exact episode (and position) to resume.
    var resumeEpisode: Episode?
    var resumeSeconds: Double?

    var isSeries: Bool { type == "series" }
}

struct Episode: Identifiable, Hashable {
    let id: String
    let season: Int
    let number: Int
    let title: String
    let overview: String?
}

struct StreamOption: Identifiable, Hashable {
    let id = UUID()
    let title: String
    let detail: String
    let url: URL
}

struct HomeRow: Identifiable {
    let id: String
    let title: String
    let items: [MediaItem]
}
