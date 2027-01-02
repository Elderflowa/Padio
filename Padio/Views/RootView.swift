import SwiftUI

struct RootView: View {
    @EnvironmentObject var app: AppState
    @ObservedObject private var themes = ThemeStore.shared

    var body: some View {
        GeometryReader { geo in
            ZStack {
                Theme.bg.ignoresSafeArea()
                content
                if let toast = app.toast {
                    VStack {
                        Text(toast)
                            .font(.system(size: 26 * (geo.size.height / 1080), weight: .semibold))
                            .foregroundColor(.white)
                            .padding(.horizontal, 28 * (geo.size.height / 1080))
                            .padding(.vertical, 14 * (geo.size.height / 1080))
                            .background(Capsule().fill(Color.black.opacity(0.8)))
                            .padding(.top, 40 * (geo.size.height / 1080))
                        Spacer()
                    }
                    .allowsHitTesting(false)
                }
            }
            .environment(\.u, max(geo.size.height, 1) / 1080)
        }
        .ignoresSafeArea()
        .preferredColorScheme(.dark)
        .id(themes.currentId)
    }

    @ViewBuilder private var content: some View {
        switch app.stack.last {
        case .none:
            HomeView()
        case .some(.detail(let item)):
            DetailView(item: item).id("detail-\(app.stack.count)")
        case .some(.streams(let item, let episode)):
            StreamsView(item: item, episode: episode).id("streams-\(app.stack.count)")
        case .some(.addons):
            AddonsScreen().id("addons-\(app.stack.count)")
        case .some(.catalogs):
            CatalogsScreen().id("catalogs-\(app.stack.count)")
        case .some(.collection(let key)):
            CollectionScreen(key: key).id("collection-\(app.stack.count)")
        case .some(.search):
            SearchScreen().id("search-\(app.stack.count)")
        case .some(.settings):
            SettingsScreen().id("settings-\(app.stack.count)")
        case .some(.player(let request)):
            PlayerScreen(request: request).id("player-\(app.stack.count)")
        }
    }
}

/// The phone always shows the touch companion app; the TV UI lives on the monitor.
struct PhoneRoot: View {
    @ObservedObject private var app = AppState.shared
    @ObservedObject private var themes = ThemeStore.shared
    @ObservedObject private var settings = Settings.shared

    var body: some View {
        Group {
            if settings.onboarded {
                PhoneApp()
            } else {
                WelcomeView()
            }
        }
            .id(themes.currentId)
            .tint(themes.current.accent)
            .environmentObject(app)
            .preferredColorScheme(.dark)
    }
}
