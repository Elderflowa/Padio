import Foundation

/// Finds English titles for catalog items whose catalog lists them in romaji / another language.
/// Results are cached on disk so they only get looked up once.
enum TitleResolver {
    private static let lock = NSLock()
    private static var cache: [String: String] = {
        (UserDefaults.standard.dictionary(forKey: "titleCache") as? [String: String]) ?? [:]
    }()

    static func key(_ item: MediaItem) -> String { "\(item.type)/\(item.id)" }

    /// IMDb ids come from Cinemeta-style catalogs, which are already in English.
    static func needsLookup(_ item: MediaItem) -> Bool {
        item.source == .stremio && item.type != "collection" && !item.id.hasPrefix("tt") && cached(item) == nil
    }

    static func cached(_ item: MediaItem) -> String? {
        lock.lock(); defer { lock.unlock() }
        return cache[key(item)]
    }

    static func resolve(_ item: MediaItem) async {
        guard let name = await AddonClient.metaName(type: item.type, id: item.id) else { return }
        lock.lock()
        cache[key(item)] = name
        let snapshot = cache
        lock.unlock()
        if snapshot.count % 10 == 0 { UserDefaults.standard.set(snapshot, forKey: "titleCache") }
    }

    static func flush() {
        lock.lock(); let snapshot = cache; lock.unlock()
        UserDefaults.standard.set(snapshot, forKey: "titleCache")
    }
}
