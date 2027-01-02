import SwiftUI
import UniformTypeIdentifiers

/// Touch companion app. With a monitor connected it browses on the monitor and remote-controls it;
/// without one it works as a normal phone app.
struct PhoneApp: View {
    @EnvironmentObject var app: AppState
    @State private var detail: MediaItem?
    @State private var collection: Collections.Collection?

    var body: some View {
        TabView(selection: $app.phoneTab) {
            PhoneBrowse(open: open)
                .tabItem { Label("Browse", systemImage: "square.grid.2x2.fill") }.tag(0)
            PhoneSearch(open: open)
                .tabItem { Label("Search", systemImage: "magnifyingglass") }.tag(1)
            PhoneSettings()
                .tabItem { Label("Settings", systemImage: "gearshape.fill") }.tag(2)
        }
        .sheet(item: $collection) { c in
            CollectionSheet(collection: c) { item in
                collection = nil
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { detail = item }
            }
        }
        .sheet(item: $detail) { item in
            PhoneDetailView(item: item, onPlay: play).environmentObject(app)
        }
        .fullScreenCover(item: $app.localPlayer) { request in
            LocalPlayerCover(request: request).environmentObject(app)
        }
    }

    private func open(_ item: MediaItem) {
        if let c = Collections.find(item) { collection = c; return }
        if app.externalConnected {
            if let episode = item.resumeEpisode { app.play(item, episode: episode) } else { app.push(.detail(item)) }
        } else {
            detail = item
        }
    }

    private func play(_ request: PlayRequest) {
        if !app.externalConnected, CastManager.shared.isConnected {
            detail = nil
            CastManager.shared.load(request)
        } else if app.externalConnected {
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
            PlayerScreen(request: request, local: true)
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
    @State private var subs: [MPVPlayer.SubTrack] = []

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
        case .some(.collection): return "Collection"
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
                    Menu {
                        Button("Off") { player.selectSubtitle(nil); subs = player.subtitleTracks() }
                        ForEach(subs) { track in
                            Button {
                                player.selectSubtitle(track.id)
                                subs = player.subtitleTracks()
                            } label: {
                                if track.selected { Label(track.title, systemImage: "checkmark") } else { Text(track.title) }
                            }
                        }
                    } label: { Image(systemName: "captions.bubble") }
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
        .onReceive(Timer.publish(every: 2, on: .main, in: .common).autoconnect()) { _ in
            if playing != nil { subs = player.subtitleTracks() }
        }
    }
}

// MARK: - Browse

struct PhonePoster: View {
    let item: MediaItem
    /// Shows a large rank number beside the poster (Top 10 rows).
    var rank: Int? = nil
    var body: some View {
        HStack(alignment: .bottom, spacing: -14) {
            if let rank {
                Text("\(rank)")
                    .font(.system(size: 96, weight: .heavy))
                    .foregroundColor(Theme.accent.opacity(0.9))
                    .minimumScaleFactor(0.5)
                    .frame(width: rank == 10 ? 100 : 62, height: 183, alignment: .bottomTrailing)
                    .padding(.bottom, 16)
            }
            VStack(alignment: .leading, spacing: 6) {
                RemoteImage(url: item.poster)
                    .frame(width: 122, height: 183)
                    .clipShape(RoundedRectangle(cornerRadius: 10))
                Text(item.name).font(.caption).lineLimit(1).frame(width: 122, alignment: .leading)
            }
        }
    }
}

struct PhoneBrowse: View {
    let open: (MediaItem) -> Void
    @EnvironmentObject var app: AppState
    @ObservedObject private var home = HomeModel.shared
    @ObservedObject private var prefs = CatalogPrefs.shared
    @ObservedObject private var cast = CastManager.shared

    private var showHero: Bool { !app.externalConnected && prefs.heroEnabled && !heroItems.isEmpty }

    /// Items from the chosen hero catalogs, interleaved, that have artwork.
    private var heroItems: [MediaItem] {
        let ids = prefs.heroIds.isEmpty ? ["builtin:top10movies", "builtin:top10series"] : prefs.heroIds
        let rows = ids.compactMap { id in home.allRows.first { $0.id == id } }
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
                    if app.externalConnected {
                        MonitorCard().padding(.top, 120)
                    } else if cast.isConnected {
                        CastCard().padding(.top, showHero ? 0 : 8)
                    }
                    if showHero {
                        PhoneHero(items: heroItems, open: open)
                    }
                    if !app.externalConnected, home.rows.isEmpty {
                        Text(home.loading ? "Loading…" : "Nothing to show. Pull down to reload.")
                            .foregroundColor(.secondary).padding(.horizontal)
                    }
                    ForEach(app.externalConnected ? [] : home.rows) { row in
                        VStack(alignment: .leading, spacing: 8) {
                            Text(row.title).font(.headline).padding(.horizontal)
                            ScrollView(.horizontal, showsIndicators: false) {
                                LazyHStack(spacing: 12) {
                                    ForEach(Array(row.items.enumerated()), id: \.offset) { index, item in
                                        Button { open(item) } label: {
                                            if row.id == "builtin:collections" {
                                                CollectionTile(item: item)
                                            } else if row.id.hasPrefix("builtin:top10") {
                                                RankedPoster(item: item, rank: index + 1)
                                            } else {
                                                PhonePoster(item: item)
                                            }
                                        }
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
            .background(Theme.bg.ignoresSafeArea())
            .ignoresSafeArea(edges: showHero ? .top : [])
            .navigationTitle("Padio")
            .toolbar(showHero ? .hidden : .automatic, for: .navigationBar)
            .refreshable { await Task { await home.reload() }.value }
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
                if app.externalConnected { MonitorCard().padding(.bottom, 8) } else { CastCard().padding(.bottom, 8) }
                if searching { ProgressView().padding() }
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 110), spacing: 12)], spacing: 16) {
                    ForEach(Array(results.enumerated()), id: \.offset) { _, item in
                        Button { open(item) } label: { PhonePoster(item: item) }.buttonStyle(.plain)
                    }
                }
                .padding(.horizontal)
            }
            .background(Theme.bg.ignoresSafeArea())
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
    @State private var castPicker = false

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
            .background(Theme.bg.ignoresSafeArea())
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    if !app.externalConnected {
                        Button { castPicker = true } label: {
                            Image(systemName: CastManager.shared.isConnected ? "tv.and.mediabox.fill" : "tv.and.mediabox")
                        }
                    }
                }
                ToolbarItem(placement: .topBarTrailing) { Button("Close") { dismiss() } }
            }
            .navigationBarTitleDisplayMode(.inline)
        }
        .sheet(isPresented: $castPicker) { CastPickerSheet() }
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
                        StreamRowBody(stream: stream, k: 0.6)
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(Theme.bg.ignoresSafeArea())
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
    private var height: CGFloat { min(max(UIScreen.main.bounds.height * 0.62, 460), 620) }

    var body: some View {
        ZStack(alignment: .bottom) {
            TabView(selection: $index) {
                ForEach(Array(items.enumerated()), id: \.offset) { i, item in
                    slide(item).tag(i)
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .never))

            HStack(spacing: 8) {
                ForEach(0..<items.count, id: \.self) { i in
                    Capsule()
                        .fill(Color.white.opacity(i == index ? 1 : 0.4))
                        .frame(width: i == index ? 30 : 9, height: 9)
                }
            }
            .animation(.easeInOut(duration: 0.25), value: index)
            .padding(.bottom, 22)
            .allowsHitTesting(false)
        }
        .frame(height: height)
        .clipShape(BottomRounded(radius: 34))
        .onReceive(timer) { _ in
            guard items.count > 1 else { return }
            withAnimation { index = (index + 1) % items.count }
        }
        .onChange(of: items.count) { _ in index = 0 }
    }

    private func slide(_ item: MediaItem) -> some View {
        ZStack(alignment: .bottom) {
            GeometryReader { geo in
                RemoteImage(url: item.background ?? item.poster)
                    .frame(width: geo.size.width, height: geo.size.height)
                    .clipped()
            }
            LinearGradient(colors: [Theme.bg.opacity(0.55), .clear], startPoint: .top, endPoint: .init(x: 0.5, y: 0.2))
            LinearGradient(stops: [
                .init(color: .clear, location: 0.38),
                .init(color: Theme.bg.opacity(0.7), location: 0.68),
                .init(color: Theme.bg, location: 1),
            ], startPoint: .top, endPoint: .bottom)
            VStack(spacing: 12) {
                Text(item.name)
                    .font(.system(size: 34, weight: .heavy))
                    .foregroundColor(.white)
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
                    .shadow(color: .black.opacity(0.5), radius: 8)
                HStack(spacing: 8) {
                    Text(item.type == "series" ? "Series" : "Movie")
                        .font(.system(size: 17, weight: .semibold)).foregroundColor(.white)
                    if let rating = item.rating {
                        Text("·").foregroundColor(.white.opacity(0.7))
                        Text("IMDb")
                            .font(.system(size: 13, weight: .black))
                            .foregroundColor(.black)
                            .padding(.horizontal, 6).padding(.vertical, 2)
                            .background(RoundedRectangle(cornerRadius: 4).fill(Theme.yellow))
                        Text(rating).font(.system(size: 17, weight: .bold)).foregroundColor(Theme.yellow)
                    }
                    if let year = item.year {
                        Text("·").foregroundColor(.white.opacity(0.7))
                        Text(year).font(.system(size: 17, weight: .semibold)).foregroundColor(.white)
                    }
                }
                Button { open(item) } label: {
                    Text("View Details")
                        .font(.system(size: 19, weight: .bold))
                        .foregroundColor(.black)
                        .padding(.horizontal, 44).padding(.vertical, 15)
                        .background(Capsule().fill(Color(white: 0.96)))
                }
                .padding(.top, 6)
            }
            .padding(.horizontal, 24)
            .padding(.bottom, 58)
        }
        .contentShape(Rectangle())
        .onTapGesture { open(item) }
    }
}

struct BottomRounded: Shape {
    let radius: CGFloat
    func path(in rect: CGRect) -> Path {
        Path(UIBezierPath(roundedRect: rect, byRoundingCorners: [.bottomLeft, .bottomRight],
                          cornerRadii: CGSize(width: radius, height: radius)).cgPath)
    }
}
