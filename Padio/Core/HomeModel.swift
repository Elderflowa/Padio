import SwiftUI

final class HomeModel: ObservableObject {
    static let shared = HomeModel()

    @Published var rows: [HomeRow] = []
    @Published var row = 0
    @Published var col = 0
    @Published var loading = false
    private var loaded = false

    var selected: MediaItem? {
        guard rows.indices.contains(row), rows[row].items.indices.contains(col) else { return nil }
        return rows[row].items[col]
    }

    func loadIfNeeded() async {
        if loaded { return }
        await reload()
    }

    func reload() async {
        loading = true
        async let movies = StremioClient.catalog(type: "movie", id: "top")
        async let series = StremioClient.catalog(type: "series", id: "top")
        async let topMovies = StremioClient.catalog(type: "movie", id: "imdbRating")
        async let topSeries = StremioClient.catalog(type: "series", id: "imdbRating")
        async let jellyfin = JellyfinClient.homeRows()

        var all: [HomeRow] = await jellyfin
        let lists: [(String, String, [MediaItem])] = [
            ("pm", "Popular movies", await movies),
            ("ps", "Popular series", await series),
            ("tm", "Top rated movies", await topMovies),
            ("ts", "Top rated series", await topSeries),
        ]
        for (id, title, items) in lists where !items.isEmpty {
            all.append(HomeRow(id: id, title: title, items: items))
        }
        rows = all
        row = 0
        col = 0
        loaded = true
        loading = false
    }

    func move(_ action: PadAction) {
        guard !rows.isEmpty else { return }
        switch action {
        case .up: row = max(row - 1, 0)
        case .down: row = min(row + 1, rows.count - 1)
        case .left: col = max(col - 1, 0)
        case .right: col = min(col + 1, rows[row].items.count - 1)
        default: break
        }
        col = min(col, max(rows[row].items.count - 1, 0))
    }
}
