import SwiftUI
import UniformTypeIdentifiers

/// Touch companion app. With a monitor connected it browses on the monitor and remote-controls it;
/// without one it works as a normal phone app.
struct PhoneApp: View {
    @EnvironmentObject var app: AppState
    @State private var detail: MediaItem?

    var body: some View {
        TabView {
            PhoneBrowse(open: open)
                .tabItem { Label("Browse", systemImage: "square.grid.2x2.fill") }
            PhoneSearch(open: open)
                .tabItem { Label("Search", systemImage: "magnifyingglass") }
            PhoneSettings()
                .tabItem { Label("Settings", systemImage: "gearshape.fill") }
        }
        .sheet(item: $detail) { item in
            PhoneDetailView(item: item, onPlay: play).environmentObject(app)
        }
        .fullScreenCover(item: $app.localPlayer) { request in
            LocalPlayerCover(request: request).environmentObject(app)
        }
    }

    private func open(_ item: MediaItem) {
        if app.externalConnected {
            if let episode = item.resumeEpisode { app.play(item, episode: episode) } else { app.push(.detail(item)) }
        } else {
            detail = item
        }
    }

    private func play(_ request: PlayRequest) {
        if app.externalConnected {
            detail = nil
            app.push(.player(request))
        } else {
            detail = nil
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { app.localPlayer = request }
        }
    }
}

struct LocalPlayerCover: View {
    let request: PlayRequest
    @EnvironmentObject var app: AppState

    var body: some View {
        GeometryReader { geo in
            PlayerScreen(request: request)
                .environment(\.u, max(geo.size.height, 1) / 1080)
                .overlay(alignment: .topTrailing) {
                    Button { app.localPlayer = nil } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 30))
                            .foregroundColor(.white.opacity(0.85))
                            .padding(16)
                    }
                }
        }
        .background(Color.black.ignoresSafeArea())
        .preferredColorScheme(.dark)
    }
}

// MARK: - Monitor remote

struct MonitorCard: View {
    @EnvironmentObject var app: AppState
    @ObservedObject private var player = MPVPlayer.shared

    private var playing: PlayRequest? {
        if case .player(let request)? = app.stack.last { return request }
        return nil
    }

    private var screenName: String {
        switch app.stack.last {
        case .none: return "Home"
        case .some(.detail): return "Title details"
        case .some(.streams): return "Choosing a stream"
        case .some(.player): return "Playing"
        case .some(.settings), .some(.addons), .some(.catalogs): return "Settings"
        case .some(.search): return "Search"
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Image(systemName: "tv.fill")
                Text("Monitor connected").font(.headline)
                Spacer()
                Text(screenName).font(.subheadline).foregroundColor(.secondary)
            }
            if let playing {
                Text(playing.title).font(.subheadline).lineLimit(1)
                Text("\(formatTime(player.position)) / \(formatTime(player.duration))")
                    .font(.caption).foregroundColor(.secondary)
                HStack(spacing: 28) {
                    Button { player.seek(by: -10) } label: { Image(systemName: "gobackward.10") }
                    Button { player.togglePause() } label: { Image(systemName: player.isPaused ? "play.fill" : "pause.fill") }
                    Button { player.seek(by: 10) } label: { Image(systemName: "goforward.10") }
                    Spacer()
                    Button { app.pop() } label: { Label("Stop", systemImage: "stop.fill") }
                }
                .font(.title2)
            } else if !app.stack.isEmpty {
                Button { app.pop() } label: { Label("Back on monitor", systemImage: "chevron.backward") }
            } else {
                Text("Pick something below or use the controller on the monitor.")
                    .font(.footnote).foregroundColor(.secondary)
            }
        }
        .padding(16)
        .background(RoundedRectangle(cornerRadius: 16).fill(Theme.card))
        .padding(.horizontal)
    }
}

// MARK: - Browse

struct PhonePoster: View {
    let item: MediaItem
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            RemoteImage(url: item.poster)
                .frame(width: 122, height: 183)
                .clipShape(RoundedRectangle(cornerRadius: 10))
            Text(item.name).font(.caption).lineLimit(1).frame(width: 122, alignment: .leading)
        }
    }
}

struct PhoneBrowse: View {
    let open: (MediaItem) -> Void
    @EnvironmentObject var app: AppState
    @ObservedObject private var home = HomeModel.shared
    @ObservedObject private var prefs = CatalogPrefs.shared

    /// Items from the chosen hero catalogs, interleaved, that have artwork.
    private var heroItems: [MediaItem] {
        let rows = prefs.heroIds.compactMap { id in home.allRows.first { $0.id == id } }
        let lists = rows.map { $0.items.filter { $0.background != nil || $0.poster != nil }.prefix(6) }
        var out: [MediaItem] = []
        var seen = Set<String>()
        for i in 0..<6 {
            for list in lists where i < list.count {
                let item = list[list.startIndex + i]
                if seen.insert(item.id).inserted { out.append(item) }
            }
        }
        return out
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 22) {
                    if prefs.heroEnabled, !heroItems.isEmpty {
                        PhoneHero(items: heroItems, open: open)
                    }
                    if app.externalConnected { MonitorCard() }
                    if home.rows.isEmpty {
                        Text(home.loading ? "Loading…" : "Nothing to show. Pull down to reload.")
                            .foregroundColor(.secondary).padding(.horizontal)
                    }
                    ForEach(home.rows) { row in
                        VStack(alignment: .leading, spacing: 8) {
                            Text(row.title).font(.headline).padding(.horizontal)
                            ScrollView(.horizontal, showsIndicators: false) {
                                LazyHStack(spacing: 12) {
                                    ForEach(Array(row.items.enumerated()), id: \.offset) { _, item in
                                        Button { open(item) } label: { PhonePoster(item: item) }
                                            .buttonStyle(.plain)
                                    }
                                }
                                .padding(.horizontal)
                            }
                        }
                    }
                }
                .padding(.vertical)
            }
            .navigationTitle("Padio")
            .toolbar(prefs.heroEnabled && !heroItems.isEmpty ? .hidden : .automatic, for: .navigationBar)
            .refreshable { await home.reload() }
        }
        .task { await home.loadIfNeeded() }
    }
}

struct PhoneSearch: View {
    let open: (MediaItem) -> Void
    @EnvironmentObject var app: AppState
    @State private var query = ""
    @State private var results: [MediaItem] = []
    @State private var searching = false

    var body: some View {
        NavigationStack {
            ScrollView {
                if app.externalConnected { MonitorCard().padding(.bottom, 8) }
                if searching { ProgressView().padding() }
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 110), spacing: 12)], spacing: 16) {
                    ForEach(Array(results.enumerated()), id: \.offset) { _, item in
                        Button { open(item) } label: { PhonePoster(item: item) }.buttonStyle(.plain)
                    }
                }
                .padding(.horizontal)
            }
            .navigationTitle("Search")
            .searchable(text: $query, prompt: "Movies and series")
            .onSubmit(of: .search) { run() }
        }
    }

    private func run() {
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !term.isEmpty else { return }
        searching = true
        Task {
            async let jf = JellyfinClient.search(term)
            async let addons = AddonClient.search(term)
            let combined = await jf + addons
            await MainActor.run { results = combined; searching = false }
        }
    }
}

// MARK: - Detail

struct StreamTarget: Identifiable {
    let item: MediaItem
    let episode: Episode?
    var id: String { item.id + (episode?.id ?? "") }
}

struct PhoneDetailView: View {
    let item: MediaItem
    let onPlay: (PlayRequest) -> Void
    @EnvironmentObject var app: AppState
    @StateObject private var model: DetailModel
    @Environment(\.dismiss) private var dismiss
    @State private var target: StreamTarget?

    init(item: MediaItem, onPlay: @escaping (PlayRequest) -> Void) {
        self.item = item
        self.onPlay = onPlay
        _model = StateObject(wrappedValue: DetailModel(item))
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    RemoteImage(url: model.item.background)
                        .frame(height: 200).clipped()
                    VStack(alignment: .leading, spacing: 12) {
                        Text(model.item.name).font(.title.bold())
                        Text([model.item.year, model.item.rating.map { "★ \($0)" }].compactMap { $0 }.joined(separator: "  ·  "))
                            .foregroundColor(.secondary)
                        if let overview = model.item.overview { Text(overview).font(.subheadline) }
                        if model.item.isSeries { episodes } else {
                            Button { start(nil) } label: {
                                Label("Play", systemImage: "play.fill").frame(maxWidth: .infinity)
                            }
                            .buttonStyle(.borderedProminent).controlSize(.large)
                        }
                    }
                    .padding(.horizontal)
                }
            }
            .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("Close") { dismiss() } } }
            .navigationBarTitleDisplayMode(.inline)
        }
        .task { await model.load() }
        .sheet(item: $target) { target in
            PhoneStreamsView(target: target) { request in
                self.target = nil
                onPlay(request)
            }
            .environmentObject(app)
        }
    }

    @ViewBuilder private var episodes: some View {
        if model.loading {
            ProgressView()
        } else if model.seasons.isEmpty {
            Text("No episodes found").foregroundColor(.secondary)
        } else {
            Picker("Season", selection: $model.seasonIndex) {
                ForEach(Array(model.seasons.enumerated()), id: \.offset) { index, season in
                    Text(season == 0 ? "Specials" : "Season \(season)").tag(index)
                }
            }
            .pickerStyle(.menu)
            ForEach(model.seasonEpisodes) { episode in
                Button { start(episode) } label: {
                    HStack(alignment: .top, spacing: 12) {
                        Text("\(episode.number)").font(.headline).frame(width: 30)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(episode.title).font(.subheadline.weight(.semibold)).multilineTextAlignment(.leading)
                            if let overview = episode.overview {
                                Text(overview).font(.caption).foregroundColor(.secondary).lineLimit(2).multilineTextAlignment(.leading)
                            }
                        }
                        Spacer()
                        Image(systemName: "play.circle")
                    }
                    .padding(10)
                    .background(RoundedRectangle(cornerRadius: 12).fill(Theme.card))
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func start(_ episode: Episode?) {
        if model.item.source == .jellyfin {
            if let request = app.jellyfinRequest(model.item, episode: episode) { onPlay(request) }
        } else {
            target = StreamTarget(item: model.item, episode: episode)
        }
    }
}

struct PhoneStreamsView: View {
    let target: StreamTarget
    let onPick: (PlayRequest) -> Void
    @EnvironmentObject var app: AppState
    @StateObject private var model = StreamsModel()
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                if model.loading {
                    HStack { ProgressView(); Text("Finding streams…") }
                } else if model.streams.isEmpty {
                    Text(Settings.shared.torboxKey.isEmpty
                         ? "No streams. Add your Torbox key in Settings."
                         : "No streams found.")
                        .foregroundColor(.secondary)
                }
                ForEach(model.streams) { stream in
                    Button {
                        onPick(app.streamRequest(target.item, episode: target.episode, stream: stream))
                    } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(stream.title).font(.subheadline.weight(.bold)).foregroundColor(Theme.accent)
                            Text(stream.detail).font(.caption).foregroundColor(.secondary).lineLimit(3)
                        }
                    }
                }
            }
            .navigationTitle("Choose a stream")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("Close") { dismiss() } } }
        }
        .task { await model.load(item: target.item, episode: target.episode) }
    }
}


// MARK: - Hero

struct PhoneHero: View {
    let items: [MediaItem]
    let open: (MediaItem) -> Void
    @State private var index = 0
    private let timer = Timer.publish(every: 7, on: .main, in: .common).autoconnect()

    var body: some View {
        TabView(selection: $index) {
            ForEach(Array(items.enumerated()), id: \.offset) { i, item in
                ZStack(alignment: .bottomLeading) {
                    GeometryReader { geo in
                        RemoteImage(url: item.background ?? item.poster)
                            .frame(width: geo.size.width, height: geo.size.height)
                            .clipped()
                    }
                    LinearGradient(colors: [.clear, Theme.bg.opacity(0.55), Theme.bg], startPoint: .center, endPoint: .bottom)
                    LinearGradient(colors: [Theme.bg.opacity(0.5), .clear], startPoint: .top, endPoint: .init(x: 0.5, y: 0.25))
                    VStack(alignment: .leading, spacing: 10) {
                        Text(item.name)
                            .font(.system(size: 32, weight: .heavy))
                            .foregroundColor(.white)
                            .lineLimit(2)
                        let meta = [item.type == "series" ? "Series" : "Movie", item.year, item.rating.map { "★ \($0)" }]
                            .compactMap { $0 }.joined(separator: "  ·  ")
                        Text(meta).font(.subheadline.weight(.medium)).foregroundColor(.white.opacity(0.8))
                        if let overview = item.overview {
                            Text(overview).font(.footnote).foregroundColor(.white.opacity(0.7)).lineLimit(2)
                        }
                        Button { open(item) } label: {
                            Label("Play", systemImage: "play.fill")
                                .font(.headline)
                                .foregroundColor(.black)
                                .padding(.horizontal, 28).padding(.vertical, 11)
                                .background(Capsule().fill(Color.white))
                        }
                        .padding(.top, 4)
                    }
                    .padding(.horizontal, 20)
                    .padding(.bottom, 44)
                }
                .contentShape(Rectangle())
                .onTapGesture { open(item) }
                .tag(i)
            }
        }
        .tabViewStyle(.page(indexDisplayMode: .always))
        .frame(height: 520)
        .onReceive(timer) { _ in
            guard items.count > 1 else { return }
            withAnimation { index = (index + 1) % items.count }
        }
        .onChange(of: items.count) { _ in index = 0 }
    }
}
