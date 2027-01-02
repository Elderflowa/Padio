import Foundation

struct Addon: Codable, Identifiable, Hashable {
    var url: String      // manifest URL
    var name: String
    var enabled = true
    var id: String { url }
}

/// The user's installed Stremio addons (manifest URLs), in priority order.
final class AddonStore: ObservableObject {
    static let shared = AddonStore()
    private let key = "addons"

    @Published var addons: [Addon] { didSet { save() } }

    init() {
        if let data = UserDefaults.standard.data(forKey: key),
           let saved = try? JSONDecoder().decode([Addon].self, from: data), !saved.isEmpty {
            addons = saved
        } else {
            addons = [
                Addon(url: "https://v3-cinemeta.strem.io/manifest.json", name: "Cinemeta"),
                Addon(url: "https://torrentio.strem.fun/manifest.json", name: "Torrentio"),
            ]
        }
    }

    private func save() {
        if let data = try? JSONEncoder().encode(addons) { UserDefaults.standard.set(data, forKey: key) }
    }

    static func normalize(_ input: String) -> String {
        var url = input.trimmingCharacters(in: .whitespacesAndNewlines)
        if url.hasPrefix("stremio://") { url = "https://" + url.dropFirst("stremio://".count) }
        if !url.contains("://") { url = "https://" + url }
        if !url.hasSuffix("manifest.json") {
            while url.hasSuffix("/") { url.removeLast() }
            url += "/manifest.json"
        }
        return url
    }

    /// Fetches the manifest and installs the addon. Returns an error message or nil.
    func add(_ input: String) async -> String? {
        let url = Self.normalize(input)
        if addons.contains(where: { $0.url == url }) { return "Already installed" }
        guard let manifest = await AddonClient.manifest(for: Addon(url: url, name: "")) else {
            return "Couldn't read that addon's manifest"
        }
        await MainActor.run {
            addons.append(Addon(url: url, name: manifest.name ?? URL(string: url)?.host ?? "Addon"))
        }
        return nil
    }

    /// Imports addons from a Nuvio / NuvioSync backup (or any JSON with an addon list).
    /// Returns a human-readable summary.
    func importJSON(_ data: Data) -> String {
        guard let root = try? JSONSerialization.jsonObject(with: data) else { return "That isn't valid JSON" }
        func list(_ any: Any?) -> [[String: Any]]? { any as? [[String: Any]] }
        var entries: [[String: Any]]?
        if let dict = root as? [String: Any] {
            entries = list((dict["original"] as? [String: Any])?["addons"]) ?? list(dict["addons"])
        } else {
            entries = list(root)
        }
        // Padio exports also carry catalog edits and hero settings.
        let original = (root as? [String: Any]).flatMap { ($0["original"] as? [String: Any]) ?? $0 }
        if let cats = original?["catalogs"] as? [[String: Any]] {
            let sorted = cats.sorted { ($0["sort_order"] as? Int ?? 0) < ($1["sort_order"] as? Int ?? 0) }
            let prefs = CatalogPrefs.shared
            prefs.order = sorted.compactMap { $0["id"] as? String }
            prefs.hidden = sorted.filter { $0["hidden"] as? Bool == true }.compactMap { $0["id"] as? String }
            var names: [String: String] = [:]
            for c in sorted { if let id = c["id"] as? String, let n = c["name"] as? String, !n.isEmpty { names[id] = n } }
            prefs.names = names
        }
        if let hero = original?["hero"] as? [String: Any] {
            let prefs = CatalogPrefs.shared
            prefs.heroEnabled = hero["enabled"] as? Bool ?? prefs.heroEnabled
            prefs.heroIds = hero["ids"] as? [String] ?? prefs.heroIds
        }
        guard var found = entries else { return "No addons found in that file" }
        found.sort { ($0["sort_order"] as? Int ?? 0) < ($1["sort_order"] as? Int ?? 0) }
        var added = 0, skipped = 0
        var updated = addons
        for entry in found {
            guard let raw = (entry["url"] ?? entry["manifestUrl"]) as? String else { continue }
            let url = Self.normalize(raw)
            if updated.contains(where: { $0.url == url }) { skipped += 1; continue }
            let name = (entry["name"] as? String) ?? URL(string: url)?.host ?? "Addon"
            updated.append(Addon(url: url, name: name, enabled: entry["enabled"] as? Bool ?? true))
            added += 1
        }
        addons = updated
        return "Imported \(added) addon\(added == 1 ? "" : "s")" + (skipped > 0 ? ", \(skipped) already installed" : "")
    }

    /// Current config (addons, home row edits, hero) as JSON, in the same shape the importer reads.
    func exportJSON() -> Data? {
        let prefs = CatalogPrefs.shared
        let rows = prefs.ordered(HomeModel.shared.allRows)
        let addonList: [[String: Any]] = addons.enumerated().map { i, a in
            ["url": a.url, "name": a.name, "enabled": a.enabled, "sort_order": i]
        }
        let catalogs: [[String: Any]] = rows.enumerated().map { i, r in
            ["id": r.id, "title": r.title, "name": prefs.names[r.id] ?? "",
             "hidden": prefs.hidden.contains(r.id), "sort_order": i]
        }
        let root: [String: Any] = [
            "app": "Padio", "backupVersion": "1.0.0",
            "createdAt": ISO8601DateFormatter().string(from: Date()),
            "includedSections": ["addons", "catalogs", "hero"],
            "original": [
                "addons": addonList, "catalogs": catalogs,
                "hero": ["enabled": prefs.heroEnabled, "ids": prefs.heroIds],
            ],
        ]
        return try? JSONSerialization.data(withJSONObject: root, options: [.prettyPrinted, .sortedKeys])
    }

    func remove(at index: Int) {
        guard addons.indices.contains(index) else { return }
        addons.remove(at: index)
    }

    func move(_ index: Int, by delta: Int) -> Int {
        let target = index + delta
        guard addons.indices.contains(index), addons.indices.contains(target) else { return index }
        addons.swapAt(index, target)
        return target
    }

    func toggle(at index: Int) {
        guard addons.indices.contains(index) else { return }
        addons[index].enabled.toggle()
    }
}

/// Which home rows are shown, and in what order.
final class CatalogPrefs: ObservableObject {
    static let shared = CatalogPrefs()
    @Published var order: [String] { didSet { UserDefaults.standard.set(order, forKey: "catalogOrder") } }
    @Published var hidden: [String] { didSet { UserDefaults.standard.set(hidden, forKey: "catalogHidden") } }

    /// Custom display names, keyed by row id.
    @Published var names: [String: String] { didSet { UserDefaults.standard.set(names, forKey: "catalogNames") } }
    @Published var heroEnabled: Bool { didSet { UserDefaults.standard.set(heroEnabled, forKey: "heroEnabled") } }
    /// Padio's built-in catalogs (Top 10, New, genres …). On by default.
    @Published var builtinEnabled: Bool { didSet { UserDefaults.standard.set(builtinEnabled, forKey: "builtinCatalogs") } }
    /// Master switch for every catalog that comes from an installed addon.
    @Published var addonCatalogsEnabled: Bool { didSet { UserDefaults.standard.set(addonCatalogsEnabled, forKey: "addonCatalogs") } }
    @Published var heroIds: [String] { didSet { UserDefaults.standard.set(heroIds, forKey: "heroIds") } }

    func title(_ row: HomeRow) -> String { names[row.id].flatMap { $0.isEmpty ? nil : $0 } ?? row.title }

    func rename(_ id: String, to name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { names.removeValue(forKey: id) } else { names[id] = trimmed }
    }

    func toggleHero(_ id: String) {
        if let i = heroIds.firstIndex(of: id) { heroIds.remove(at: i) }
        else { heroIds.append(id); if heroIds.count > 2 { heroIds.removeFirst() } }
    }

    init() {
        names = (UserDefaults.standard.dictionary(forKey: "catalogNames") as? [String: String]) ?? [:]
        heroEnabled = UserDefaults.standard.object(forKey: "heroEnabled") as? Bool ?? true
        heroIds = UserDefaults.standard.stringArray(forKey: "heroIds") ?? []
        builtinEnabled = UserDefaults.standard.object(forKey: "builtinCatalogs") as? Bool ?? true
        addonCatalogsEnabled = UserDefaults.standard.object(forKey: "addonCatalogs") as? Bool ?? true
        order = UserDefaults.standard.stringArray(forKey: "catalogOrder") ?? []
        hidden = UserDefaults.standard.stringArray(forKey: "catalogHidden") ?? []
    }

    func apply(_ rows: [HomeRow]) -> [HomeRow] {
        ordered(rows).filter { !hidden.contains($0.id) }
            .map { HomeRow(id: $0.id, title: title($0), items: $0.items) }
    }

    func ordered(_ rows: [HomeRow]) -> [HomeRow] {
        rows.enumerated().sorted { a, b in
            let ia = order.firstIndex(of: a.element.id) ?? (order.count + a.offset)
            let ib = order.firstIndex(of: b.element.id) ?? (order.count + b.offset)
            return ia < ib
        }.map { $0.element }
    }

    func toggle(_ id: String) {
        if let index = hidden.firstIndex(of: id) { hidden.remove(at: index) } else { hidden.append(id) }
    }

    /// Moves a row within the full (unfiltered) list and stores that order.
    func move(_ id: String, by delta: Int, in rows: [HomeRow]) {
        var ids = ordered(rows).map { $0.id }
        guard let index = ids.firstIndex(of: id), ids.indices.contains(index + delta) else { return }
        ids.swapAt(index, index + delta)
        order = ids
    }
}
