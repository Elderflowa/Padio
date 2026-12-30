import SwiftUI
import Combine

enum PadAction { case up, down, left, right, a, b, x, y, lb, rb, lt, rt, menu }

struct PlayRequest: Hashable {
    let title: String
    let subtitle: String?
    let url: URL
    var progressKey: String = ""
    var startAt: Double? = nil
    var jellyfinItemId: String? = nil
    /// Stremio type / video id used to look up subtitles from addons (nil for Jellyfin).
    var subType: String? = nil
    var subVideoId: String? = nil
}

enum Route: Hashable {
    case detail(MediaItem)
    case streams(MediaItem, Episode?)
    case player(PlayRequest)
    case settings
    case addons
    case catalogs
    case search
}

final class AppState: ObservableObject {
    static let shared = AppState()

    @Published var stack: [Route] = []
    @Published var externalConnected = false
    @Published var toast: String?
    @Published var showSettings = false
    /// Phone-only playback (no monitor connected).
    @Published var localPlayer: PlayRequest?
    @Published var phoneTab = 0
    /// Set when the monitor is unplugged mid-playback, so replugging resumes at the same spot.
    var pendingResume: (url: String, position: Double)?
    let input = PassthroughSubject<PadAction, Never>()
    let settings = Settings.shared

    private var toastWork: DispatchWorkItem?

    func push(_ route: Route) { stack.append(route) }
    func pop() { if !stack.isEmpty { stack.removeLast() } }

    func episodeLabel(_ item: MediaItem, _ episode: Episode?) -> String {
        guard let episode else { return item.name }
        return "\(item.name) · S\(episode.season)E\(episode.number) \(episode.title)"
    }

    /// Jellyfin plays directly; returns nil for Stremio titles (they need a stream pick).
    func jellyfinRequest(_ item: MediaItem, episode: Episode?) -> PlayRequest? {
        guard item.source == .jellyfin else { return nil }
        let id = episode?.id ?? item.id
        guard let url = JellyfinClient.playURL(itemId: id) else { return nil }
        let key = "jf:\(id)"
        let serverStart = (episode == nil || episode?.id == item.resumeEpisode?.id) ? item.resumeSeconds : nil
        return PlayRequest(
            title: episodeLabel(item, episode), subtitle: nil, url: url,
            progressKey: key, startAt: ProgressStore.resume(key) ?? serverStart, jellyfinItemId: id
        )
    }

    func streamRequest(_ item: MediaItem, episode: Episode?, stream: StreamOption) -> PlayRequest {
        let key = "st:\(episode?.id ?? item.id)"
        return PlayRequest(
            title: episodeLabel(item, episode), subtitle: stream.title, url: stream.url,
            progressKey: key, startAt: ProgressStore.resume(key),
            subType: item.type, subVideoId: episode?.id ?? item.id
        )
    }

    func play(_ item: MediaItem, episode: Episode?) {
        if item.source == .jellyfin {
            guard let request = jellyfinRequest(item, episode: episode) else { return showToast("Bad Jellyfin address") }
            push(.player(request))
        } else {
            push(.streams(item, episode))
        }
    }

    func showToast(_ text: String) {
        toast = text
        toastWork?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.toast = nil }
        toastWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.5, execute: work)
    }
}

final class Settings: ObservableObject {
    static let shared = Settings()
    private let defaults = UserDefaults.standard

    @Published var torboxKey: String { didSet { defaults.set(torboxKey, forKey: "torboxKey") } }
    @Published var jellyfinURL: String { didSet { defaults.set(jellyfinURL, forKey: "jellyfinURL") } }
    @Published var jellyfinUser: String { didSet { defaults.set(jellyfinUser, forKey: "jellyfinUser") } }
    @Published var jellyfinPassword: String { didSet { defaults.set(jellyfinPassword, forKey: "jellyfinPassword") } }
    @Published var jellyfinToken: String { didSet { defaults.set(jellyfinToken, forKey: "jellyfinToken") } }
    @Published var jellyfinUserId: String { didSet { defaults.set(jellyfinUserId, forKey: "jellyfinUserId") } }
    /// Preferred subtitle language (ISO 639-2) or "off".
    @Published var subtitleLang: String { didSet { defaults.set(subtitleLang, forKey: "subtitleLang") } }

    /// "english" (default) looks up English titles; "original" keeps the catalog's names.
    @Published var titleLang: String { didSet { defaults.set(titleLang, forKey: "titleLang") } }
    /// False until the user has signed in or chosen a local account on first launch.
    @Published var onboarded: Bool { didSet { defaults.set(onboarded, forKey: "onboarded") } }

    init() {
        titleLang = defaults.string(forKey: "titleLang") ?? "english"
        onboarded = defaults.bool(forKey: "onboarded")
        torboxKey = defaults.string(forKey: "torboxKey") ?? ""
        jellyfinURL = defaults.string(forKey: "jellyfinURL") ?? ""
        jellyfinUser = defaults.string(forKey: "jellyfinUser") ?? ""
        jellyfinPassword = defaults.string(forKey: "jellyfinPassword") ?? ""
        jellyfinToken = defaults.string(forKey: "jellyfinToken") ?? ""
        jellyfinUserId = defaults.string(forKey: "jellyfinUserId") ?? ""
        subtitleLang = defaults.string(forKey: "subtitleLang") ?? "eng"
    }

    var jellyfinConfigured: Bool { !jellyfinURL.isEmpty && !jellyfinUser.isEmpty }
}

extension PlayRequest: Identifiable {
    var id: String { url.absoluteString }
}
