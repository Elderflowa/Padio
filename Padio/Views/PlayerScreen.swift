import SwiftUI

struct PlayerSurface: UIViewRepresentable {
    func makeUIView(context: Context) -> PlayerHostView { PlayerHostView() }
    func updateUIView(_ uiView: PlayerHostView, context: Context) {}
}

final class PlayerHostView: UIView {
    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .black
        let layer = MPVPlayer.shared.metalLayer
        layer.removeFromSuperlayer()
        self.layer.addSublayer(layer)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func layoutSubviews() {
        super.layoutSubviews()
        MPVPlayer.shared.layout(size: bounds.size, scale: window?.screen.nativeScale ?? UIScreen.main.nativeScale)
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        setNeedsLayout()
    }
}

struct PlayerScreen: View {
    let request: PlayRequest
    /// True for the phone's own full-screen player (as opposed to the monitor's).
    var local = false
    @EnvironmentObject var app: AppState
    @ObservedObject private var player = MPVPlayer.shared
    @Environment(\.u) private var u
    @State private var showControls = true
    @State private var hideTask: Task<Void, Never>?
    @State private var lastSave = Date()
    @State private var subMenu: [MPVPlayer.SubTrack]?
    @State private var subIndex = 0

    private var controlsVisible: Bool {
        player.isPaused || showControls
    }

    var body: some View {
        ZStack {
            PlayerSurface().ignoresSafeArea()
            if player.isLoading && player.errorText == nil {
                ProgressView().scaleEffect(2.5 * u).tint(.white)
            }
            if let error = player.errorText {
                Text(error)
                    .font(.system(size: 34 * u, weight: .semibold))
                    .foregroundColor(.white)
                    .padding(30 * u)
                    .background(RoundedRectangle(cornerRadius: 20 * u).fill(Color.black.opacity(0.8)))
            }
            if player.isPaused && !player.isLoading {
                Image(systemName: "pause.fill")
                    .font(.system(size: 90 * u, weight: .bold))
                    .foregroundColor(.white)
                    .frame(width: 200 * u, height: 200 * u)
                    .background(Circle().fill(Color.black.opacity(0.55)))
            }
            if controlsVisible && subMenu == nil { overlay }
            if let tracks = subMenu { subtitlePanel(tracks) }
            if app.localPlayer != nil && subMenu == nil && controlsVisible {
                VStack { HStack {
                    Spacer()
                    Button { openSubMenu() } label: {
                        Image(systemName: "captions.bubble.fill").font(.system(size: 26)).foregroundColor(.white.opacity(0.9)).padding(16)
                    }
                    .padding(.trailing, 56)
                }; Spacer() }
            }
        }
        .contentShape(Rectangle())
        .onTapGesture { handle(.a) }
        .animation(.easeOut(duration: 0.15), value: controlsVisible)
        .onAppear {
            poke()
            var start = request.startAt
            if let pending = app.pendingResume, pending.url == request.url.absoluteString {
                start = pending.position
                app.pendingResume = nil
            }
            player.play(request.url, start: start)
            loadSubtitles()
            if let start { app.showToast("Resuming from \(formatTime(start))") }
        }
        .onDisappear {
            let position = player.position, duration = player.duration
            // Still on the player route: the screen went away (monitor unplugged), not the user. Remember where we were.
            if case .player? = app.stack.last, app.localPlayer == nil, position > 1 {
                app.pendingResume = (request.url.absoluteString, position)
            }
            // The monitor went away and playback moved to the phone: leave mpv running.
            if !local && app.localPlayer != nil { return }
            ProgressStore.save(request.progressKey, position: position, duration: duration)
            if let id = request.jellyfinItemId { Task { await JellyfinClient.reportStopped(itemId: id, seconds: position) } }
            player.stop()
        }
        .onReceive(app.input) { handle($0) }
        .onReceive(Timer.publish(every: 0.5, on: .main, in: .common).autoconnect()) {
            if $0.timeIntervalSince(lastSave) > 10, player.duration > 0 {
                lastSave = $0
                ProgressStore.save(request.progressKey, position: player.position, duration: player.duration)
            }
        }
    }

    private func openSubMenu() {
        let tracks = player.subtitleTracks()
        subMenu = tracks
        subIndex = (tracks.firstIndex { $0.selected }).map { $0 + 1 } ?? 0
    }

    private func chooseSub(_ index: Int) {
        guard let tracks = subMenu else { return }
        if index == 0 { player.selectSubtitle(nil); app.showToast("Subtitles: off") }
        else if tracks.indices.contains(index - 1) {
            player.selectSubtitle(tracks[index - 1].id)
            app.showToast("Subtitles: \(tracks[index - 1].title)")
        }
        subMenu = nil
        poke()
        if player.isPaused { player.togglePause() }
    }

    private func subtitlePanel(_ tracks: [MPVPlayer.SubTrack]) -> some View {
        HStack {
            Spacer()
            VStack(alignment: .leading, spacing: 10 * u) {
                Text("Subtitles").font(.system(size: 36 * u, weight: .bold)).foregroundColor(.white)
                ScrollViewReader { proxy in
                    ScrollView(showsIndicators: false) {
                        VStack(spacing: 8 * u) {
                            ForEach(0...tracks.count, id: \.self) { i in
                                let label = i == 0 ? "Off" : tracks[i - 1].title
                                let active = i == 0 ? !tracks.contains { $0.selected } : tracks[i - 1].selected
                                HStack {
                                    Text(label).font(.system(size: 26 * u, weight: .semibold)).foregroundColor(.white).lineLimit(1)
                                    Spacer()
                                    if active { Image(systemName: "checkmark").foregroundColor(Theme.accent) }
                                }
                                .padding(.horizontal, 20 * u).padding(.vertical, 14 * u)
                                .background(RoundedRectangle(cornerRadius: 12 * u).fill(Color.white.opacity(i == subIndex ? 0.28 : 0.08)))
                                .id(i)
                                .onTapGesture { chooseSub(i) }
                            }
                        }
                    }
                    .onChange(of: subIndex) { proxy.scrollTo($0, anchor: .center) }
                }
                if app.localPlayer == nil {
                    HintBar(items: [("A", Theme.green, "Select"), ("B", Theme.red, "Close"), ("D-pad ▲▼", nil, "Choose")])
                }
            }
            .padding(28 * u)
            .frame(width: 560 * u)
            .background(RoundedRectangle(cornerRadius: 24 * u).fill(Color.black.opacity(0.88)))
            .padding(40 * u)
        }
    }

    /// Fetches addon subtitles, adds them to mpv and turns on the preferred language.
    private func loadSubtitles() {
        guard let type = request.subType, let videoId = request.subVideoId else { return }
        Task {
            let found = await AddonClient.subtitles(type: type, videoId: videoId)
            guard !found.isEmpty else { return }
            // wait for the file to be open before adding tracks
            for _ in 0..<40 where player.duration <= 0 { try? await Task.sleep(nanoseconds: 500_000_000) }
            let preferred = Settings.shared.subtitleLang
            var perLanguage: [String: Int] = [:]
            var selected = false
            var added = 0
            for option in found {
                let key = Subtitles.alpha2(option.lang)
                let limit = (preferred != "off" && Subtitles.matches(option.lang, preferred)) ? 5 : 2
                guard perLanguage[key, default: 0] < limit, added < 40 else { continue }
                perLanguage[key, default: 0] += 1
                added += 1
                let pick = !selected && preferred != "off" && Subtitles.matches(option.lang, preferred)
                if pick { selected = true }
                player.addSubtitle(option.url, title: option.label, lang: option.lang, select: pick)
            }
            if !selected { player.selectSubtitle(nil) }
        }
    }

    /// Shows the controls and hides them again after a few seconds without input.
    private func poke() {
        showControls = true
        hideTask?.cancel()
        hideTask = Task {
            try? await Task.sleep(nanoseconds: 4_000_000_000)
            if !Task.isCancelled { showControls = false }
        }
    }

    private func closePlayer() {
        if app.localPlayer != nil { app.localPlayer = nil } else { app.pop() }
    }

    private func handle(_ action: PadAction) {
        poke()
        if let tracks = subMenu {
            switch action {
            case .up: subIndex = max(subIndex - 1, 0)
            case .down: subIndex = min(subIndex + 1, tracks.count)
            case .a: chooseSub(subIndex)
            case .b, .y: subMenu = nil
            default: break
            }
            return
        }
        switch action {
        case .a: player.togglePause()
        case .b: closePlayer()
        case .left, .lb: player.seek(by: -10)
        case .right, .rb: player.seek(by: 10)
        case .lt: player.seek(by: -60)
        case .rt: player.seek(by: 60)
        case .up: app.showToast("Volume \(player.changeVolume(by: 5))")
        case .down: app.showToast("Volume \(player.changeVolume(by: -5))")
        case .x: app.showToast(player.cycleAudio())
        case .y: openSubMenu()
        case .menu: break
        }
    }

    private var overlay: some View {
        VStack {
            LinearGradient(colors: [.black.opacity(0.8), .clear], startPoint: .top, endPoint: .bottom)
                .frame(height: 220 * u)
                .overlay(alignment: .topLeading) {
                    VStack(alignment: .leading, spacing: 6 * u) {
                        Text(request.title)
                            .font(.system(size: 44 * u, weight: .bold))
                            .foregroundColor(.white)
                            .lineLimit(1)
                        if let subtitle = request.subtitle {
                            Text(subtitle.replacingOccurrences(of: "\n", with: "  ·  "))
                                .font(.system(size: 22 * u))
                                .foregroundColor(.white.opacity(0.7))
                                .lineLimit(1)
                        }
                    }
                    .padding(.horizontal, 70 * u)
                    .padding(.top, 50 * u)
                }
            Spacer()
            VStack(spacing: 22 * u) {
                if player.isPaused { legend } else {
                    HintBar(items: [("A", Theme.green, "Pause"), ("B", Theme.red, "Back"), ("X", Theme.blue, "Audio"),
                                    ("Y", Theme.yellow, "Subtitles"), ("LB RB", nil, "±10s")])
                }
                HStack(spacing: 20 * u) {
                    Text(formatTime(player.position)).font(.system(size: 26 * u, weight: .medium))
                    ProgressView(value: min(player.position, max(player.duration, 1)), total: max(player.duration, 1))
                        .tint(.white)
                        .scaleEffect(x: 1, y: 2.2 * u, anchor: .center)
                    Text(formatTime(player.duration)).font(.system(size: 26 * u, weight: .medium))
                }
                .foregroundColor(.white)
            }
            .padding(.horizontal, 70 * u)
            .padding(.top, 40 * u)
            .padding(.bottom, 44 * u)
            .background(LinearGradient(colors: [.clear, .black.opacity(0.85)], startPoint: .top, endPoint: .bottom))
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
    }

    private var legend: some View {
        HStack(spacing: 26 * u) {
            Hint(key: "A", color: Theme.green, text: "Play")
            Hint(key: "B", color: Theme.red, text: "Back")
            Hint(key: "X", color: Theme.blue, text: "Audio")
            Hint(key: "Y", color: Theme.yellow, text: "Subtitles")
            Hint(key: "LB RB", color: nil, text: "±10s")
            Hint(key: "LT RT", color: nil, text: "±60s")
            Hint(key: "D-pad ◀ ▶", color: nil, text: "Seek")
            Hint(key: "D-pad ▲ ▼", color: nil, text: "Volume")
        }
        .padding(.horizontal, 28 * u)
        .padding(.vertical, 16 * u)
        .background(RoundedRectangle(cornerRadius: 26 * u).fill(Color.black.opacity(0.6)))
    }
}
