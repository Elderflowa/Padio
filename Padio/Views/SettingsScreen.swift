import SwiftUI

/// Controller-navigable settings with the on-screen keyboard.
struct SettingsScreen: View {
    @EnvironmentObject var app: AppState
    @ObservedObject private var settings = Settings.shared
    @Environment(\.u) private var u

    private enum Row: Hashable { case integrations, subLang, torbox, jfURL, jfUser, jfPass, signIn, addons, catalogs, reload }
    private enum Page { case root, integrations }
    @State private var page: Page = .root
    private var rows: [Row] {
        page == .root ? [.integrations, .subLang, .addons, .catalogs, .reload] : [.torbox, .jfURL, .jfUser, .jfPass, .signIn]
    }

    @State private var index = 0
    @State private var keyboard: KeyboardModel?
    @State private var editing: Row?
    @State private var status = ""
    @State private var busy = false
    @State private var confirmReload = false

    var body: some View {
        ZStack {
            Theme.bg.ignoresSafeArea()
            VStack(alignment: .leading, spacing: 18 * u) {
                Text(page == .root ? "Settings" : "Integrations")
                    .font(.system(size: 64 * u, weight: .bold))
                    .foregroundColor(.white)
                ForEach(Array(rows.enumerated()), id: \.offset) { i, row in
                    rowView(row, selected: i == index && keyboard == nil)
                }
                if !status.isEmpty {
                    Text(status)
                        .font(.system(size: 26 * u))
                        .foregroundColor(.white.opacity(0.8))
                        .lineLimit(3)
                }
                Spacer()
                HintBar(items: [("A", Theme.green, "Edit / open"), ("B", Theme.red, "Back"), ("D-pad ▲▼", nil, "Select")])
            }
            .padding(.horizontal, 120 * u)
            .padding(.vertical, 60 * u)
            .frame(maxWidth: .infinity, alignment: .leading)

            if let keyboard {
                VStack {
                    Spacer()
                    KeyboardView(model: keyboard).padding(.bottom, 30 * u)
                }
                .transition(.move(edge: .bottom))
            }
        }
        .overlay { if confirmReload { ReloadConfirmDialog() } }
        .onReceive(app.input) { handle($0) }
    }

    private func title(_ row: Row) -> String {
        switch row {
        case .integrations: return "Integrations"
        case .subLang: return "Subtitle language"
        case .torbox: return "Torbox API key"
        case .jfURL: return "Jellyfin server"
        case .jfUser: return "Jellyfin username"
        case .jfPass: return "Jellyfin password"
        case .signIn: return busy ? "Signing in…" : "Sign in to Jellyfin"
        case .addons: return "Addons"
        case .catalogs: return "Home rows"
        case .reload: return "Reload catalogs"
        }
    }

    private func value(_ row: Row) -> String {
        switch row {
        case .integrations: return "Jellyfin, Torbox  ›"
        case .subLang: return Subtitles.languages.first { $0.0 == settings.subtitleLang }?.1 ?? "English"
        case .torbox: return settings.torboxKey.isEmpty ? "not set" : String(repeating: "•", count: min(settings.torboxKey.count, 16))
        case .jfURL: return settings.jellyfinURL.isEmpty ? "not set" : settings.jellyfinURL
        case .jfUser: return settings.jellyfinUser.isEmpty ? "not set" : settings.jellyfinUser
        case .jfPass: return settings.jellyfinPassword.isEmpty ? "not set" : "••••••••"
        case .signIn: return settings.jellyfinToken.isEmpty ? "" : "signed in"
        case .addons: return "\(AddonStore.shared.addons.count) installed  ›"
        case .catalogs: return "show / hide / reorder  ›"
        case .reload: return ""
        }
    }

    private func current(_ row: Row) -> String {
        switch row {
        case .torbox: return settings.torboxKey
        case .jfURL: return settings.jellyfinURL
        case .jfUser: return settings.jellyfinUser
        case .jfPass: return settings.jellyfinPassword
        default: return ""
        }
    }

    private func rowView(_ row: Row, selected: Bool) -> some View {
        HStack {
            Text(title(row))
                .font(.system(size: 32 * u, weight: .semibold))
                .foregroundColor(.white)
            Spacer()
            Text(value(row))
                .font(.system(size: 28 * u))
                .foregroundColor(.white.opacity(0.7))
                .lineLimit(1)
        }
        .padding(.horizontal, 30 * u)
        .padding(.vertical, 22 * u)
        .background(RoundedRectangle(cornerRadius: 16 * u).fill(Color.white.opacity(selected ? 0.22 : 0.07)))
        .overlay(RoundedRectangle(cornerRadius: 16 * u).stroke(Color.white, lineWidth: selected ? 4 * u : 0))
    }

    private func handle(_ action: PadAction) {
        if confirmReload {
            if action == .a { confirmReload = false; status = "Reloading catalogs…"; Task { await HomeModel.shared.reload() } }
            else if action == .b { confirmReload = false }
            return
        }
        if let keyboard, let editing {
            switch keyboard.handle(action) {
            case .done:
                commit(editing, keyboard.text)
                self.keyboard = nil
                self.editing = nil
            case .cancel:
                self.keyboard = nil
                self.editing = nil
            case .none: break
            }
            return
        }
        switch action {
        case .b:
            if page == .integrations { page = .root; index = 0 } else { app.pop() }
        case .up: index = max(index - 1, 0)
        case .down: index = min(index + 1, rows.count - 1)
        case .a: activate(rows[index])
        default: break
        }
    }

    private func activate(_ row: Row) {
        switch row {
        case .integrations: page = .integrations; index = 0
        case .subLang:
            let codes = Subtitles.languages.map { $0.0 }
            let next = ((codes.firstIndex(of: settings.subtitleLang) ?? 0) + 1) % codes.count
            settings.subtitleLang = codes[next]
        case .torbox, .jfURL, .jfUser, .jfPass:
            editing = row
            keyboard = KeyboardModel(title: title(row), text: current(row), secure: row == .jfPass)
        case .signIn:
            guard !busy else { return }
            busy = true
            status = "Signing in…"
            settings.jellyfinToken = ""
            Task {
                let error = await JellyfinClient.signIn()
                status = error ?? "Signed in to Jellyfin"
                busy = false
                if error == nil { await HomeModel.shared.reload() }
            }
        case .addons: app.push(.addons)
        case .catalogs: app.push(.catalogs)
        case .reload:
            confirmReload = true
        }
    }

    private func commit(_ row: Row, _ text: String) {
        let clean = text.trimmingCharacters(in: .whitespacesAndNewlines)
        switch row {
        case .torbox: settings.torboxKey = clean
        case .jfURL: settings.jellyfinURL = clean; settings.jellyfinToken = ""
        case .jfUser: settings.jellyfinUser = clean; settings.jellyfinToken = ""
        case .jfPass: settings.jellyfinPassword = text; settings.jellyfinToken = ""
        default: break
        }
    }
}
