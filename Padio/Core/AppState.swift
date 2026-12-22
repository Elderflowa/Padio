import SwiftUI
import Combine

enum PadAction { case up, down, left, right, a, b, x, y, lb, rb, lt, rt, menu }

struct PlayRequest: Hashable {
    let title: String
    let subtitle: String?
    let url: URL
}

enum Route: Hashable {
    case detail(MediaItem)
    case streams(MediaItem, Episode?)
    case player(PlayRequest)
    case settings
}

final class AppState: ObservableObject {
    static let shared = AppState()

    @Published var stack: [Route] = []
    @Published var externalConnected = false
    @Published var toast: String?
    @Published var showSettings = false
    let input = PassthroughSubject<PadAction, Never>()
    let settings = Settings.shared

    private var toastWork: DispatchWorkItem?

    func push(_ route: Route) { stack.append(route) }
    func pop() { if !stack.isEmpty { stack.removeLast() } }

    func play(_ item: MediaItem, episode: Episode?) {
        if item.source == .jellyfin {
            let id = episode?.id ?? item.id
            guard let url = JellyfinClient.playURL(itemId: id) else { return showToast("Bad Jellyfin address") }
            var title = item.name
            if let episode { title += " · S\(episode.season)E\(episode.number) \(episode.title)" }
            push(.player(PlayRequest(title: title, subtitle: nil, url: url)))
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

    init() {
        torboxKey = defaults.string(forKey: "torboxKey") ?? ""
        jellyfinURL = defaults.string(forKey: "jellyfinURL") ?? ""
        jellyfinUser = defaults.string(forKey: "jellyfinUser") ?? ""
        jellyfinPassword = defaults.string(forKey: "jellyfinPassword") ?? ""
        jellyfinToken = defaults.string(forKey: "jellyfinToken") ?? ""
        jellyfinUserId = defaults.string(forKey: "jellyfinUserId") ?? ""
    }

    var jellyfinConfigured: Bool { !jellyfinURL.isEmpty && !jellyfinUser.isEmpty }
}
