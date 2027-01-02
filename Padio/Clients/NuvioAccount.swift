import Foundation

/// Nuvio account (api.nuvio.tv, Supabase-compatible). Documented public API.
final class NuvioAccount: ObservableObject {
    static let shared = NuvioAccount()
    static let base = "https://api.nuvio.tv"
    static let key = "sb_publishable_1Clq8rlTVACkdcZuqr6_AD__xUUC_EN"

    struct Profile: Identifiable, Hashable {
        var id: Int            // profile_index
        var name: String
        var usesPrimaryAddons: Bool
        var avatarId: String? = nil
        var avatarURL: String? = nil
        var colorHex: String? = nil
    }

    struct Stats {
        var watching = 0
        var saved = 0
        var watched = 0
        var watchedSeconds: Double = 0
    }

    private let d = UserDefaults.standard
    @Published var email: String { didSet { d.set(email, forKey: "nuvioEmail") } }
    @Published var accessToken: String { didSet { Keychain.set(accessToken, for: "nuvioAccess") } }
    @Published var refreshToken: String { didSet { Keychain.set(refreshToken, for: "nuvioRefresh") } }
    @Published var profileIndex: Int { didSet { d.set(profileIndex, forKey: "nuvioProfile") } }

    var signedIn: Bool { !refreshToken.isEmpty }

    init() {
        email = d.string(forKey: "nuvioEmail") ?? ""
        accessToken = Keychain.migrated("nuvioAccess")
        refreshToken = Keychain.migrated("nuvioRefresh")
        let p = d.integer(forKey: "nuvioProfile")
        profileIndex = p == 0 ? 1 : p
    }

    // MARK: Auth

    /// Returns an error message or nil.
    func signIn(email: String, password: String) async -> String? {
        let (data, code) = await request("/auth/v1/token?grant_type=password", body: ["email": email, "password": password], auth: false)
        guard code == 200, let json = try? JSONSerialization.jsonObject(with: data ?? Data()) as? [String: Any],
              let at = json["access_token"] as? String, let rt = json["refresh_token"] as? String else {
            return message(data) ?? "Sign-in failed (\(code))"
        }
        await MainActor.run { self.email = email; self.accessToken = at; self.refreshToken = rt }
        return nil
    }

    func signOut() {
        let token = accessToken
        accessToken = ""; refreshToken = ""
        Task {
            var r = URLRequest(url: URL(string: Self.base + "/auth/v1/logout")!)
            r.httpMethod = "POST"
            r.setValue(Self.key, forHTTPHeaderField: "apikey")
            r.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
            _ = try? await URLSession.shared.data(for: r)
        }
    }

    private func refresh() async -> Bool {
        guard !refreshToken.isEmpty else { return false }
        let (data, code) = await request("/auth/v1/token?grant_type=refresh_token", body: ["refresh_token": refreshToken], auth: false)
        guard code == 200, let json = try? JSONSerialization.jsonObject(with: data ?? Data()) as? [String: Any],
              let at = json["access_token"] as? String, let rt = json["refresh_token"] as? String else { return false }
        await MainActor.run { self.accessToken = at; self.refreshToken = rt }
        return true
    }

    // MARK: Data

    func profiles() async -> [Profile]? {
        guard let (data, code) = await authed("/rest/v1/rpc/sync_pull_profiles", body: [:]), code == 200,
              let arr = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] else { return nil }
        return arr.compactMap { o in
            guard let i = o["profile_index"] as? Int else { return nil }
            let custom = o["avatar_url"] as? String
            return Profile(id: i, name: o["name"] as? String ?? "Profile \(i)",
                           usesPrimaryAddons: o["uses_primary_addons"] as? Bool ?? false,
                           avatarId: o["avatar_id"] as? String,
                           avatarURL: (custom?.isEmpty ?? true) ? nil : custom,
                           colorHex: o["avatar_color_hex"] as? String)
        }.sorted { $0.id < $1.id }
    }

    func addons(profile: Int) async -> [Addon]? {
        guard let (data, code) = await authed("/rest/v1/addons?select=*&profile_id=eq.\(profile)&order=sort_order", body: nil),
              code == 200, let arr = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] else { return nil }
        return arr.compactMap { o in
            guard let url = o["url"] as? String else { return nil }
            let n = (o["name"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? URL(string: url)?.host ?? "Addon"
            return Addon(url: AddonStore.normalize(url), name: n, enabled: o["enabled"] as? Bool ?? true)
        }
    }

    /// Fully replaces the profile's addons on the server.
    func pushAddons(_ list: [Addon], profile: Int) async -> String? {
        let items: [[String: Any]] = list.enumerated().map { i, a in
            ["url": a.url, "name": a.name, "enabled": a.enabled, "sort_order": i]
        }
        guard let (data, code) = await authed("/rest/v1/rpc/sync_push_addons",
                                              body: ["p_profile_id": profile, "p_addons": items]) else { return "Not signed in" }
        return (200..<300).contains(code) ? nil : (message(data) ?? "Push failed (\(code))")
    }

    /// Signs in and replaces Padio's addons with the account's (profile 1 unless told otherwise).
    func signInAndPull(email: String, password: String) async -> String? {
        if let e = await signIn(email: email, password: password) { return e }
        let list = await profiles() ?? []
        let sel = list.first { $0.id == profileIndex } ?? list.first
        let target = (sel?.usesPrimaryAddons ?? false) ? 1 : (sel?.id ?? 1)
        if let addons = await addons(profile: target), !addons.isEmpty {
            await MainActor.run { AddonStore.shared.addons = addons }
        }
        return nil
    }

    /// Picture for a profile: its custom URL, or the catalog avatar it picked.
    func avatar(for profile: Profile) async -> URL? {
        if let u = profile.avatarURL, let url = URL(string: u) { return url }
        guard let id = profile.avatarId else { return nil }
        let (data, code) = await request("/rest/v1/rpc/get_avatar_catalog", body: [:], auth: false)
        guard code == 200, let arr = try? JSONSerialization.jsonObject(with: data ?? Data()) as? [[String: Any]],
              let entry = arr.first(where: { ($0["id"] as? String) == id }),
              let path = entry["storage_path"] as? String else { return nil }
        return URL(string: Self.base + "/storage/v1/object/public/" + path)
    }

    func stats(profile: Int) async -> Stats? {
        var out = Stats()
        if let (data, code) = await authed("/rest/v1/rpc/get_sync_overview", body: [:]), code == 200,
           let o = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            func count(_ key: String) -> Int { ((o[key] as? [String: Any])?["\(profile)"] as? Int) ?? 0 }
            out.saved = count("library_items")
            out.watched = count("watched_items")
        }
        if let (data, code) = await authed("/rest/v1/rpc/sync_pull_watch_progress", body: ["p_profile_id": profile, "p_limit": 200]),
           code == 200, let arr = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] {
            for e in arr {
                let pos = (e["position"] as? Double) ?? Double(e["position"] as? Int ?? 0)
                let dur = (e["duration"] as? Double) ?? Double(e["duration"] as? Int ?? 0)
                out.watchedSeconds += pos / 1000
                if dur <= 0 || pos / dur < 0.9 { out.watching += 1 }
            }
        }
        return out
    }

    // MARK: HTTP

    private func authed(_ path: String, body: [String: Any]?) async -> (Data, Int)? {
        guard signedIn else { return nil }
        var (data, code) = await request(path, body: body, auth: true)
        if code == 401, await refresh() { (data, code) = await request(path, body: body, auth: true) }
        return (data ?? Data(), code)
    }

    private func request(_ path: String, body: [String: Any]?, auth: Bool) async -> (Data?, Int) {
        guard let url = URL(string: Self.base + path) else { return (nil, 0) }
        var r = URLRequest(url: url)
        r.timeoutInterval = 20
        r.setValue(Self.key, forHTTPHeaderField: "apikey")
        if auth { r.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization") }
        if let body {
            r.httpMethod = "POST"
            r.setValue("application/json", forHTTPHeaderField: "Content-Type")
            r.httpBody = try? JSONSerialization.data(withJSONObject: body)
        }
        do {
            let (data, resp) = try await URLSession.shared.data(for: r)
            return (data, (resp as? HTTPURLResponse)?.statusCode ?? 0)
        } catch { return (nil, 0) }
    }

    private func message(_ data: Data?) -> String? {
        guard let data, let j = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        return (j["msg"] ?? j["error_description"] ?? j["message"]) as? String
    }
}
