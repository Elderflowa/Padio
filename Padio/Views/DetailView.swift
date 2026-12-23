import SwiftUI

final class DetailModel: ObservableObject {
    @Published var item: MediaItem
    @Published var episodes: [Episode] = []
    @Published var seasons: [Int] = []
    @Published var seasonIndex = 0
    @Published var epIndex = 0
    @Published var loading = true

    init(_ item: MediaItem) { self.item = item }

    var seasonEpisodes: [Episode] {
        guard seasons.indices.contains(seasonIndex) else { return [] }
        return episodes.filter { $0.season == seasons[seasonIndex] }
    }

    func load() async {
        if item.source == .stremio {
            let (meta, eps) = await AddonClient.details(for: item)
            item = meta
            episodes = eps
        } else {
            if item.overview == nil, let full = await JellyfinClient.details(id: item.id) {
                var merged = item
                merged.overview = full.overview
                if merged.year == nil { merged.year = full.year }
                item = merged
            }
            if item.isSeries { episodes = await JellyfinClient.episodes(seriesId: item.id) }
        }
        seasons = Array(Set(episodes.map { $0.season })).sorted()
        if let firstReal = seasons.firstIndex(where: { $0 > 0 }) { seasonIndex = firstReal }
        if let resume = item.resumeEpisode, let si = seasons.firstIndex(of: resume.season) {
            seasonIndex = si
            epIndex = seasonEpisodes.firstIndex(where: { $0.id == resume.id }) ?? 0
        }
        loading = false
    }
}

struct DetailView: View {
    @EnvironmentObject var app: AppState
    @StateObject private var model: DetailModel
    @Environment(\.u) private var u

    init(item: MediaItem) {
        _model = StateObject(wrappedValue: DetailModel(item))
    }

    var body: some View {
        ZStack {
            Theme.bg.ignoresSafeArea()
            RemoteImage(url: model.item.background)
                .opacity(0.45)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .clipped()
                .ignoresSafeArea()
            LinearGradient(colors: [Theme.bg.opacity(0.9), Theme.bg.opacity(0.35)],
                           startPoint: .leading, endPoint: .trailing)
                .ignoresSafeArea()
            HStack(alignment: .top, spacing: 70 * u) {
                info.frame(width: 760 * u, alignment: .leading)
                if model.item.isSeries { episodeList } else { playPanel }
            }
            .padding(.horizontal, 80 * u)
            .padding(.vertical, 70 * u)
            VStack {
                Spacer()
                HintBar(items: model.item.isSeries
                        ? [("A", Theme.green, "Play"), ("B", Theme.red, "Back"), ("D-pad ▲▼", nil, "Episode"), ("LB RB", nil, "Season")]
                        : [("A", Theme.green, "Play"), ("B", Theme.red, "Back")])
                    .padding(.bottom, 40 * u)
            }
        }
        .onReceive(app.input) { handle($0) }
        .task { await model.load() }
    }

    private func handle(_ action: PadAction) {
        switch action {
        case .b: app.pop()
        case .up: model.epIndex = max(model.epIndex - 1, 0)
        case .down: model.epIndex = min(model.epIndex + 1, max(model.seasonEpisodes.count - 1, 0))
        case .lb:
            model.seasonIndex = max(model.seasonIndex - 1, 0); model.epIndex = 0
        case .rb:
            model.seasonIndex = min(model.seasonIndex + 1, max(model.seasons.count - 1, 0)); model.epIndex = 0
        case .a:
            if model.item.isSeries {
                guard model.seasonEpisodes.indices.contains(model.epIndex) else { return }
                app.play(model.item, episode: model.seasonEpisodes[model.epIndex])
            } else {
                app.play(model.item, episode: nil)
            }
        default: break
        }
    }

    private var info: some View {
        VStack(alignment: .leading, spacing: 18 * u) {
            Text(model.item.name)
                .font(.system(size: 72 * u, weight: .bold))
                .foregroundColor(.white)
                .lineLimit(2)
            Text([model.item.year, model.item.rating.map { "★ \($0)" }].compactMap { $0 }.joined(separator: "  ·  "))
                .font(.system(size: 28 * u, weight: .medium))
                .foregroundColor(.white.opacity(0.8))
            if let overview = model.item.overview {
                Text(overview)
                    .font(.system(size: 28 * u))
                    .foregroundColor(.white.opacity(0.8))
                    .lineLimit(9)
            }
            Spacer()
        }
    }

    private var playPanel: some View {
        VStack {
            Text("▶  Play")
                .font(.system(size: 40 * u, weight: .bold))
                .foregroundColor(.black)
                .padding(.horizontal, 60 * u)
                .padding(.vertical, 26 * u)
                .background(Capsule().fill(Color.white))
            Spacer()
        }
        .frame(maxWidth: .infinity)
    }

    private var episodeList: some View {
        VStack(alignment: .leading, spacing: 16 * u) {
            if model.loading {
                Text("Loading…").font(.system(size: 30 * u)).foregroundColor(.white.opacity(0.7))
            } else if model.seasons.isEmpty {
                Text("No episodes found").font(.system(size: 30 * u)).foregroundColor(.white.opacity(0.7))
            } else {
                let season = model.seasons[model.seasonIndex]
                Text(season == 0 ? "Specials" : "Season \(season)")
                    .font(.system(size: 38 * u, weight: .bold))
                    .foregroundColor(.white)
                ScrollViewReader { proxy in
                    ScrollView(.vertical, showsIndicators: false) {
                        VStack(spacing: 12 * u) {
                            ForEach(Array(model.seasonEpisodes.enumerated()), id: \.offset) { index, ep in
                                episodeRow(ep, selected: index == model.epIndex).id(index)
                            }
                        }
                        .padding(.vertical, 10 * u)
                    }
                    .onChange(of: model.epIndex) { newIndex in
                        withAnimation(.easeOut(duration: 0.15)) { proxy.scrollTo(newIndex, anchor: .center) }
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .padding(.bottom, 80 * u)
    }

    private func episodeRow(_ ep: Episode, selected: Bool) -> some View {
        HStack(spacing: 20 * u) {
            Text("\(ep.number)")
                .font(.system(size: 30 * u, weight: .bold))
                .foregroundColor(.white.opacity(0.7))
                .frame(width: 60 * u)
            VStack(alignment: .leading, spacing: 4 * u) {
                Text(ep.title)
                    .font(.system(size: 30 * u, weight: .semibold))
                    .foregroundColor(.white)
                    .lineLimit(1)
                if let overview = ep.overview {
                    Text(overview)
                        .font(.system(size: 22 * u))
                        .foregroundColor(.white.opacity(0.65))
                        .lineLimit(2)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 24 * u)
        .padding(.vertical, 16 * u)
        .background(RoundedRectangle(cornerRadius: 16 * u).fill(Color.white.opacity(selected ? 0.22 : 0.07)))
        .overlay(RoundedRectangle(cornerRadius: 16 * u).stroke(Color.white, lineWidth: selected ? 4 * u : 0))
    }
}
