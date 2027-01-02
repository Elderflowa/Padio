import SwiftUI

/// Wide franchise tile for the phone's "Explore Collections" row.
struct CollectionTile: View {
    let item: MediaItem
    var body: some View {
        ZStack {
            RemoteImage(url: item.background ?? item.poster)
                .frame(width: 290, height: 165)
                .clipped()
            LinearGradient(colors: [.black.opacity(0.25), .black.opacity(0.65)], startPoint: .top, endPoint: .bottom)
            VStack(spacing: 6) {
                Text(item.name)
                    .font(.system(size: 24, weight: .heavy))
                    .multilineTextAlignment(.center)
                    .lineLimit(2).minimumScaleFactor(0.7)
                    .foregroundColor(.white)
                Text("COLLECTION")
                    .font(.system(size: 11, weight: .semibold)).tracking(5)
                    .foregroundColor(.white.opacity(0.75))
            }
            .padding(.horizontal, 16)
        }
        .frame(width: 290, height: 165)
        .clipShape(RoundedRectangle(cornerRadius: 16))
        .overlay(RoundedRectangle(cornerRadius: 16).stroke(Color.white.opacity(0.1)))
    }
}

/// Netflix-style Top 10 card: a big outlined rank number with the poster overlapping it.
struct RankedPoster: View {
    let item: MediaItem
    let rank: Int

    private var outline: some View {
        let text = Text("\(rank)").font(.system(size: 190, weight: .heavy, design: .rounded)).tracking(-12)
        let offsets: [CGSize] = [(-2, 0), (2, 0), (0, -2), (0, 2), (-1.5, -1.5), (1.5, 1.5), (-1.5, 1.5), (1.5, -1.5)]
            .map { CGSize(width: $0.0, height: $0.1) }
        return ZStack {
            ForEach(Array(offsets.enumerated()), id: \.offset) { _, o in
                text.foregroundColor(.white.opacity(0.75)).offset(o)
            }
            text.foregroundColor(Theme.bg)
        }
        .fixedSize()
        .frame(height: 183, alignment: .bottom)
        .minimumScaleFactor(0.5)
    }

    var body: some View {
        ZStack(alignment: .bottomLeading) {
            outline
                .frame(width: rank == 10 ? 150 : 96, alignment: .leading)
                .offset(x: 0, y: 26)
            ZStack(alignment: .topLeading) {
                RemoteImage(url: item.poster)
                    .frame(width: 122, height: 183)
                    .clipShape(RoundedRectangle(cornerRadius: 10))
                Text(item.isSeries ? "SERIES" : "FILM")
                    .font(.system(size: 9, weight: .heavy)).tracking(1)
                    .padding(.horizontal, 6).padding(.vertical, 3)
                    .background(Capsule().fill(Color.black.opacity(0.6)))
                    .foregroundColor(.white)
                    .padding(6)
            }
            .offset(x: rank == 10 ? 88 : 58)
        }
        .frame(width: (rank == 10 ? 88 : 58) + 122, height: 183 + 26, alignment: .bottomLeading)
        .clipped()
    }
}

/// Phone: the films in a franchise.
struct CollectionSheet: View {
    let collection: Collections.Collection
    let open: (MediaItem) -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 110), spacing: 14)], spacing: 18) {
                    ForEach(Collections.items(collection)) { item in
                        Button { open(item) } label: {
                            VStack(alignment: .leading, spacing: 6) {
                                RemoteImage(url: item.poster)
                                    .aspectRatio(2 / 3, contentMode: .fit)
                                    .clipShape(RoundedRectangle(cornerRadius: 10))
                                Text(item.name).font(.caption).lineLimit(2).multilineTextAlignment(.leading)
                                Text(item.year ?? "").font(.caption2).foregroundColor(.secondary)
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding()
            }
            .background(Theme.bg.ignoresSafeArea())
            .navigationTitle(collection.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("Close") { dismiss() } } }
        }
    }
}

/// Monitor: the films in a franchise, navigated with the d-pad.
struct CollectionScreen: View {
    let key: String
    @EnvironmentObject var app: AppState
    @Environment(\.u) private var u
    @State private var index = 0
    private let columns = 6

    private var collection: Collections.Collection? { Collections.all.first { $0.key == key } }
    private var items: [MediaItem] { collection.map(Collections.items) ?? [] }

    var body: some View {
        ZStack {
            Theme.bg.ignoresSafeArea()
            VStack(alignment: .leading, spacing: 20 * u) {
                Text(collection?.name ?? "Collection").font(.system(size: 64 * u, weight: .bold)).foregroundColor(.white)
                ScrollViewReader { proxy in
                    ScrollView(.vertical, showsIndicators: false) {
                        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 24 * u), count: columns), spacing: 28 * u) {
                            ForEach(Array(items.enumerated()), id: \.offset) { i, item in
                                PosterCard(item: item, selected: i == index).id(i)
                            }
                        }
                        .padding(.vertical, 24 * u).padding(.horizontal, 20 * u)
                    }
                    .onChange(of: index) { v in withAnimation(.easeOut(duration: 0.15)) { proxy.scrollTo(v, anchor: .center) } }
                }
                HintBar(items: [("A", Theme.green, "Open"), ("B", Theme.red, "Back"), ("D-pad", nil, "Move")])
            }
            .padding(.horizontal, 100 * u).padding(.vertical, 50 * u)
        }
        .onReceive(app.input) { action in
            switch action {
            case .left: index = max(index - 1, 0)
            case .right: index = min(index + 1, items.count - 1)
            case .up: index = max(index - columns, 0)
            case .down: index = min(index + columns, items.count - 1)
            case .a: if items.indices.contains(index) { app.push(.detail(items[index])) }
            case .b: app.pop()
            default: break
            }
        }
    }
}
