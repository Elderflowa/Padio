import SwiftUI

final class HomeModel: ObservableObject {
    static let shared = HomeModel()

    /// Every row that could be shown (before hiding/ordering).
    @Published var allRows: [HomeRow] = []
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

    @MainActor
    func reload() async {
        loading = true
        async let jellyfin = JellyfinClient.homeRows()
        async let addons = AddonClient.catalogRows()
        let fetched = await jellyfin + addons
        allRows = fetched
        applyPrefs()
        row = 0
        col = 0
        loaded = true
        loading = false
    }

    /// Re-applies hidden/ordered preferences without refetching.
    func applyPrefs() {
        rows = CatalogPrefs.shared.apply(allRows)
        row = min(row, max(rows.count - 1, 0))
        col = min(col, max((rows.isEmpty ? 0 : rows[row].items.count) - 1, 0))
    }

    func move(_ action: PadAction) {
        guard !rows.isEmpty else { return }
        switch action {
        case .up: if row > 0 { row -= 1; col = 0 }
        case .down: if row < rows.count - 1 { row += 1; col = 0 }
        case .left: col = max(col - 1, 0)
        case .right: col = min(col + 1, rows[row].items.count - 1)
        default: break
        }
        col = min(col, max(rows[row].items.count - 1, 0))
    }
}
