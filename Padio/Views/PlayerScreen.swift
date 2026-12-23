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
    @EnvironmentObject var app: AppState
    @ObservedObject private var player = MPVPlayer.shared
    @Environment(\.u) private var u
    @State private var lastInteraction = Date()
    @State private var now = Date()
    @State private var lastSave = Date()

    private var controlsVisible: Bool {
        player.isPaused || now.timeIntervalSince(lastInteraction) < 4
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
            if controlsVisible { overlay }
        }
        .contentShape(Rectangle())
        .onTapGesture { handle(.a) }
        .animation(.easeOut(duration: 0.15), value: controlsVisible)
        .onAppear {
            player.play(request.url, start: request.startAt)
            if let start = request.startAt { app.showToast("Resuming from \(formatTime(start))") }
        }
        .onDisappear {
            let position = player.position, duration = player.duration
            ProgressStore.save(request.progressKey, position: position, duration: duration)
            if let id = request.jellyfinItemId { Task { await JellyfinClient.reportStopped(itemId: id, seconds: position) } }
            player.stop()
        }
        .onReceive(app.input) { handle($0) }
        .onReceive(Timer.publish(every: 0.5, on: .main, in: .common).autoconnect()) {
            now = $0
            if $0.timeIntervalSince(lastSave) > 10, player.duration > 0 {
                lastSave = $0
                ProgressStore.save(request.progressKey, position: player.position, duration: player.duration)
            }
        }
    }

    private func closePlayer() {
        if app.localPlayer != nil { app.localPlayer = nil } else { app.pop() }
    }

    private func handle(_ action: PadAction) {
        lastInteraction = Date()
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
        case .y: app.showToast(player.cycleSubtitles())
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
                    HintBar(items: [("A", Theme.green, "Pause"), ("B", Theme.red, "Back"), ("LB RB", nil, "±10s")])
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
