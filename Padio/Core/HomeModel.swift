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
    private var rawRows: [HomeRow] = []
    private var titleTask: Task<Void, Never>?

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
        let prefs = CatalogPrefs.shared
        let wantAddons = prefs.addonCatalogsEnabled, wantBuiltin = prefs.builtinEnabled
        async let addons = wantAddons ? AddonClient.catalogRows() : []
        async let builtin = wantBuiltin ? AddonClient.builtinRows() : []
        let fetched = await jellyfin + addons + builtin
        // A failed refresh (offline, cancelled) shouldn't wipe what's already on screen.
        if fetched.isEmpty, !rawRows.isEmpty, wantAddons || wantBuiltin {
            loading = false
            return
        }
        rawRows = fetched
        retitle()
        row = 0
        col = 0
        loaded = true
        loading = false
        resolveTitles()
    }

    /// Rebuilds `allRows` from the catalog rows, using resolved English titles when that's the preference.
    @MainActor
    func retitle() {
        if Settings.shared.titleLang == "english" {
            allRows = rawRows.map { row in
                HomeRow(id: row.id, title: row.title, items: row.items.map { item in
                    var i = item
                    if let t = TitleResolver.cached(item) { i.name = t }
                    return i
                })
            }
        } else {
            allRows = rawRows
        }
        applyPrefs()
    }

    /// Looks up English names for catalog items (non-IMDb ids, e.g. anime) in the background.
    @MainActor
    func resolveTitles() {
        titleTask?.cancel()
        guard Settings.shared.titleLang == "english" else { return }
        var seen = Set<String>()
        let pending = rawRows.flatMap(\.items).filter { item in
            TitleResolver.needsLookup(item) && seen.insert(TitleResolver.key(item)).inserted
        }
        guard !pending.isEmpty else { return }
        titleTask = Task { [weak self] in
            var index = 0
            while index < pending.count, !Task.isCancelled {
                let batch = Array(pending[index..<min(index + 8, pending.count)])
                index += 8
                await withTaskGroup(of: Void.self) { group in
                    for item in batch { group.addTask { await TitleResolver.resolve(item) } }
                }
                TitleResolver.flush()
                await self?.retitle()
            }
        }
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
