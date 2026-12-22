import SwiftUI

final class StreamsModel: ObservableObject {
    @Published var streams: [StreamOption] = []
    @Published var index = 0
    @Published var loading = true

    func load(item: MediaItem, episode: Episode?) async {
        let videoId = episode?.id ?? item.id
        streams = Array(await StremioClient.streams(type: item.type, videoId: videoId, torboxKey: Settings.shared.torboxKey).prefix(40))
        loading = false
    }
}

struct StreamsView: View {
    let item: MediaItem
    let episode: Episode?
    @EnvironmentObject var app: AppState
    @StateObject private var model = StreamsModel()
    @Environment(\.u) private var u

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            RemoteImage(url: item.background)
                .opacity(0.25)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .clipped()
                .ignoresSafeArea()
            VStack(alignment: .leading, spacing: 20 * u) {
                Text(title)
                    .font(.system(size: 52 * u, weight: .bold))
                    .foregroundColor(.white)
                    .lineLimit(1)
                if model.loading {
                    Text("Finding streams…").font(.system(size: 30 * u)).foregroundColor(.white.opacity(0.7))
                } else if model.streams.isEmpty {
                    Text(Settings.shared.torboxKey.isEmpty
                         ? "No streams. Add your Torbox key in settings (☰ button, or on the phone)."
                         : "No streams found for this title.")
                        .font(.system(size: 30 * u)).foregroundColor(.white.opacity(0.7))
                } else {
                    list
                }
                Spacer(minLength: 0)
                HStack(spacing: 40 * u) {
                    Hint(key: "A", color: Theme.green, text: "Play")
                    Hint(key: "B", color: Theme.red, text: "Back")
                }
            }
            .padding(.horizontal, 80 * u)
            .padding(.vertical, 50 * u)
        }
        .onReceive(app.input) { handle($0) }
        .task { await model.load(item: item, episode: episode) }
    }

    private var title: String {
        guard let episode else { return item.name }
        return "\(item.name) · S\(episode.season)E\(episode.number)"
    }

    private func handle(_ action: PadAction) {
        switch action {
        case .b: app.pop()
        case .up: model.index = max(model.index - 1, 0)
        case .down: model.index = min(model.index + 1, max(model.streams.count - 1, 0))
        case .a:
            guard model.streams.indices.contains(model.index) else { return }
            let stream = model.streams[model.index]
            app.push(.player(PlayRequest(title: title, subtitle: stream.title, url: stream.url)))
        default: break
        }
    }

    private var list: some View {
        ScrollViewReader { proxy in
            ScrollView(.vertical, showsIndicators: false) {
                VStack(spacing: 12 * u) {
                    ForEach(Array(model.streams.enumerated()), id: \.offset) { index, stream in
                        row(stream, selected: index == model.index).id(index)
                    }
                }
                .padding(.vertical, 10 * u)
            }
            .onChange(of: model.index) { newIndex in
                withAnimation(.easeOut(duration: 0.15)) { proxy.scrollTo(newIndex, anchor: .center) }
            }
        }
    }

    private func row(_ stream: StreamOption, selected: Bool) -> some View {
        VStack(alignment: .leading, spacing: 6 * u) {
            Text(stream.title)
                .font(.system(size: 28 * u, weight: .bold))
                .foregroundColor(Theme.accent)
                .lineLimit(1)
            Text(stream.detail)
                .font(.system(size: 24 * u))
                .foregroundColor(.white.opacity(0.85))
                .lineLimit(3)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 28 * u)
        .padding(.vertical, 16 * u)
        .background(RoundedRectangle(cornerRadius: 16 * u).fill(Color.white.opacity(selected ? 0.22 : 0.07)))
        .overlay(RoundedRectangle(cornerRadius: 16 * u).stroke(Color.white, lineWidth: selected ? 4 * u : 0))
    }
}
