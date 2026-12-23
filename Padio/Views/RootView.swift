import SwiftUI

struct RootView: View {
    @EnvironmentObject var app: AppState

    var body: some View {
        GeometryReader { geo in
            ZStack {
                Color.black.ignoresSafeArea()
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
        case .some(.search):
            SearchScreen().id("search-\(app.stack.count)")
        case .some(.settings):
            SettingsScreen().id("settings-\(app.stack.count)")
        case .some(.player(let request)):
            PlayerScreen(request: request).id("player-\(app.stack.count)")
        }
    }
}

/// What the phone shows while the monitor runs the UI.
struct PhoneRoot: View {
    @ObservedObject private var app = AppState.shared

    var body: some View {
        if app.externalConnected {
            StandbyView().environmentObject(app)
        } else {
            RootView().environmentObject(app)
        }
    }
}

struct StandbyView: View {
    @EnvironmentObject var app: AppState

    var body: some View {
        NavigationView {
            SettingsForm(showsHeader: true)
                .navigationBarHidden(true)
        }
        .navigationViewStyle(.stack)
        .preferredColorScheme(.dark)
    }
}

struct SettingsForm: View {
    var showsHeader = false
    @EnvironmentObject var app: AppState
    @ObservedObject private var settings = Settings.shared
    @State private var status = ""
    @State private var busy = false

    var body: some View {
        Form {
            if showsHeader {
                Section {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Padio").font(.largeTitle.bold())
                        Text("Running on the external display. Use your controller. Set up your accounts here.")
                            .foregroundColor(.secondary)
                    }
                    .padding(.vertical, 6)
                }
            }
            Section(header: Text("Torbox")) {
                SecureField("Torbox API key", text: $settings.torboxKey)
                    .textInputAutocapitalization(.never).autocorrectionDisabled()
            }
            Section(header: Text("Jellyfin")) {
                TextField("Server (http://192.168.1.10:8096)", text: $settings.jellyfinURL)
                    .textInputAutocapitalization(.never).autocorrectionDisabled().keyboardType(.URL)
                TextField("Username", text: $settings.jellyfinUser)
                    .textInputAutocapitalization(.never).autocorrectionDisabled()
                SecureField("Password", text: $settings.jellyfinPassword)
                Button(busy ? "Signing in…" : "Sign in to Jellyfin") {
                    busy = true
                    settings.jellyfinToken = ""
                    Task {
                        let error = await JellyfinClient.signIn()
                        status = error ?? "Signed in"
                        busy = false
                    }
                }
                .disabled(busy || !settings.jellyfinConfigured)
                if !status.isEmpty { Text(status).foregroundColor(.secondary) }
            }
            Section {
                Button("Reload catalogs") {
                    Task { await HomeModel.shared.reload() }
                    app.showSettings = false
                    status = "Reloading…"
                }
            }
        }
    }
}
