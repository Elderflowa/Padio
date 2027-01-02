import SwiftUI

struct HomeView: View {
    @EnvironmentObject var app: AppState
    @ObservedObject private var model = HomeModel.shared
    @Environment(\.u) private var u
    @State private var confirmReload = false

    var body: some View {
        ZStack(alignment: .topLeading) {
            backdrop
            VStack(alignment: .leading, spacing: 0) {
                hero
                    .frame(height: 400 * u, alignment: .bottomLeading)
                    .padding(.horizontal, 80 * u)
                if model.rows.isEmpty {
                    Spacer()
                    Text(model.loading ? "Loading…" : "Nothing to show. Check your connection.")
                        .font(.system(size: 30 * u))
                        .foregroundColor(.white.opacity(0.7))
                        .padding(.horizontal, 80 * u)
                    Spacer()
                } else {
                    rowsView
                }
                HintBar(items: [("A", Theme.green, "Open"), ("X", Theme.blue, "Search"),
                                ("Y", Theme.yellow, "Reload"), ("☰", nil, "Settings"), ("D-pad", nil, "Browse")])
                .padding(.horizontal, 80 * u)
                .padding(.vertical, 22 * u)
            }
        }
        .overlay { if confirmReload { ReloadConfirmDialog() } }
        .onReceive(app.input) { handle($0) }
        .task { await model.loadIfNeeded() }
    }

    private func handle(_ action: PadAction) {
        if confirmReload {
            if action == .a { confirmReload = false; Task { await model.reload() } }
            else if action == .b { confirmReload = false }
            return
        }
        switch action {
        case .up, .down, .left, .right: model.move(action)
        case .a:
            guard let item = model.selected else { return }
            if let c = Collections.find(item) { app.push(.collection(c.key)); return }
            if let episode = item.resumeEpisode { app.play(item, episode: episode) } else { app.push(.detail(item)) }
        case .x: app.push(.search)
        case .y: confirmReload = true
        case .menu: app.push(.settings)
        default: break
        }
    }

    private var backdrop: some View {
        ZStack {
            Theme.bg
            if let url = model.selected?.background {
                RemoteImage(url: url).opacity(0.55)
            }
            LinearGradient(colors: [Theme.bg.opacity(0.1), Theme.bg.opacity(0.85), Theme.bg],
                           startPoint: .top, endPoint: .bottom)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .clipped()
        .ignoresSafeArea()
    }

    private var hero: some View {
        VStack(alignment: .leading, spacing: 12 * u) {
            if let item = model.selected {
                Text(item.name)
                    .font(.system(size: 64 * u, weight: .bold))
                    .foregroundColor(.white)
                    .lineLimit(1)
                Text([item.year, item.rating.map { "★ \($0)" }, item.isSeries ? "Series" : "Movie"]
                        .compactMap { $0 }.joined(separator: "  ·  "))
                    .font(.system(size: 26 * u, weight: .medium))
                    .foregroundColor(.white.opacity(0.8))
                if let overview = item.overview {
                    Text(overview)
                        .font(.system(size: 26 * u))
                        .foregroundColor(.white.opacity(0.75))
                        .lineLimit(3)
                        .frame(maxWidth: 1000 * u, alignment: .leading)
                }
            } else {
                Text("Padio").font(.system(size: 64 * u, weight: .bold)).foregroundColor(.white)
            }
        }
        .padding(.bottom, 24 * u)
    }

    private var rowsView: some View {
        ScrollViewReader { proxy in
            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 18 * u) {
                    ForEach(Array(model.rows.enumerated()), id: \.offset) { index, row in
                        rowView(index: index, row: row).id(index)
                    }
                }
                .padding(.bottom, 200 * u)
            }
            .onChange(of: model.row) { newRow in
                withAnimation(.easeOut(duration: 0.2)) { proxy.scrollTo(newRow, anchor: .top) }
            }
        }
    }

    private func rowView(index: Int, row: HomeRow) -> some View {
        VStack(alignment: .leading, spacing: 8 * u) {
            Text(row.title)
                .font(.system(size: 30 * u, weight: .semibold))
                .foregroundColor(.white.opacity(index == model.row ? 1 : 0.6))
                .padding(.horizontal, 80 * u)
            ScrollViewReader { rowProxy in
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(spacing: 24 * u) {
                        ForEach(Array(row.items.enumerated()), id: \.offset) { i, item in
                            PosterCard(item: item, selected: index == model.row && i == model.col)
                                .id(i)
                        }
                    }
                    .padding(.horizontal, 80 * u)
                    .padding(.vertical, 24 * u)
                }
                .onChange(of: model.col) { newCol in
                    guard index == model.row else { return }
                    withAnimation(.easeOut(duration: 0.15)) { rowProxy.scrollTo(newCol, anchor: .center) }
                }
            }
        }
    }
}

struct PosterCard: View {
    let item: MediaItem
    let selected: Bool
    @Environment(\.u) private var u
    @State private var confirmReload = false

    var body: some View {
        RemoteImage(url: item.poster)
            .frame(width: 210 * u, height: 315 * u)
            .clipShape(RoundedRectangle(cornerRadius: 14 * u))
            .overlay(
                RoundedRectangle(cornerRadius: 14 * u)
                    .stroke(Color.white, lineWidth: selected ? 5 * u : 0)
            )
            .scaleEffect(selected ? 1.08 : 1)
            .shadow(color: .black.opacity(selected ? 0.6 : 0), radius: 20 * u)
            .animation(.easeOut(duration: 0.12), value: selected)
    }
}
