import SwiftUI

/// Controller-navigable settings with the on-screen keyboard. Mirrors the phone's settings tree:
/// Account · Content (Addons, Home rows, Integrations) · Customize (Theme, Hero banner, Languages) · Tools (Reload).
struct SettingsScreen: View {
    @EnvironmentObject var app: AppState
    @ObservedObject private var settings = Settings.shared
    @ObservedObject private var nuvio = NuvioAccount.shared
    @ObservedObject private var themes = ThemeStore.shared
    @ObservedObject private var prefs = CatalogPrefs.shared
    @ObservedObject private var home = HomeModel.shared
    @Environment(\.u) private var u

    fileprivate enum Page: Hashable { case root, account, integrations, theme, hero, languages }
    fileprivate enum Row: Hashable {
        case account, addons, catalogs, integrations, theme, hero, languages, reload
        case nuvioEmail, nuvioPass, nuvioSignIn, nuvioPull, nuvioSignOut
        case torbox, jfURL, jfUser, jfPass, jfSignIn
        case themeOption(String)
        case builtinToggle, addonToggle, heroToggle, heroCatalog(String)
        case titleLang, subLang
    }

    /// Changing the theme rebuilds the screen; remember where we were so it doesn't jump back to the root.
    private static var saved: (pages: [Page], index: Int)?

    @State private var pages: [Page] = SettingsScreen.saved?.pages ?? [.root]
    @State private var index = SettingsScreen.saved?.index ?? 0
    @State private var keyboard: KeyboardModel?
    @State private var editing: Row?
    @State private var status = ""
    @State private var busy = false
    @State private var confirmReload = false
    @State private var emailInput = ""
    @State private var passInput = ""

    private var page: Page { pages.last ?? .root }

    private var rows: [Row] {
        switch page {
        case .root: return [.account, .addons, .catalogs, .integrations, .theme, .hero, .languages, .reload]
        case .account: return nuvio.signedIn ? [.nuvioPull, .nuvioSignOut] : [.nuvioEmail, .nuvioPass, .nuvioSignIn]
        case .integrations: return [.torbox, .jfURL, .jfUser, .jfPass, .jfSignIn]
        case .theme: return AppTheme.all.map { .themeOption($0.id) }
        case .hero: return [.builtinToggle, .addonToggle, .heroToggle] + (prefs.heroEnabled ? home.allRows.map { .heroCatalog($0.id) } : [])
        case .languages: return [.titleLang, .subLang]
        }
    }

    private var pageTitle: String {
        switch page {
        case .root: return "Settings"
        case .account: return "Account"
        case .integrations: return "Integrations"
        case .theme: return "Theme"
        case .hero: return "Home layout"
        case .languages: return "Languages"
        }
    }

    var body: some View {
        ZStack {
            Theme.bg.ignoresSafeArea()
            VStack(alignment: .leading, spacing: 14 * u) {
                Text(pageTitle)
                    .font(.system(size: 64 * u, weight: .bold))
                    .foregroundColor(.white)
                ScrollViewReader { proxy in
                    ScrollView(.vertical, showsIndicators: false) {
                        VStack(spacing: 14 * u) {
                            ForEach(Array(rows.enumerated()), id: \.offset) { i, row in
                                rowView(row, selected: i == index && keyboard == nil).id(i)
                            }
                        }
                        .padding(.vertical, 8 * u)
                    }
                    .onChange(of: index) { value in withAnimation(.easeOut(duration: 0.15)) { proxy.scrollTo(value, anchor: .center) } }
                }
                if !status.isEmpty {
                    Text(status)
                        .font(.system(size: 26 * u))
                        .foregroundColor(.white.opacity(0.8))
                        .lineLimit(3)
                }
                HintBar(items: [("A", Theme.green, "Select / edit"), ("B", Theme.red, "Back"), ("D-pad ▲▼", nil, "Move")])
            }
            .padding(.horizontal, 120 * u)
            .padding(.vertical, 50 * u)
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
        .onChange(of: pages) { _ in SettingsScreen.saved = (pages, index) }
        .onChange(of: index) { _ in SettingsScreen.saved = (pages, index) }
        .onAppear { index = min(index, max(rows.count - 1, 0)) }
    }

    // MARK: Row content

    private func title(_ row: Row) -> String {
        switch row {
        case .account: return "Account"
        case .addons: return "Addons"
        case .catalogs: return "Home rows"
        case .integrations: return "Integrations"
        case .theme: return "Theme"
        case .hero: return "Home layout"
        case .languages: return "Languages"
        case .reload: return "Reload catalogs"
        case .nuvioEmail: return "Nuvio email"
        case .nuvioPass: return "Nuvio password"
        case .nuvioSignIn: return busy ? "Signing in…" : "Sign in with Nuvio"
        case .nuvioPull: return busy ? "Pulling…" : "Pull addons from Nuvio"
        case .nuvioSignOut: return "Sign out"
        case .torbox: return "Torbox API key"
        case .jfURL: return "Jellyfin server"
        case .jfUser: return "Jellyfin username"
        case .jfPass: return "Jellyfin password"
        case .jfSignIn: return busy ? "Signing in…" : "Sign in to Jellyfin"
        case .themeOption(let id): return AppTheme.all.first { $0.id == id }?.name ?? id
        case .builtinToggle: return "Built-in catalogs"
        case .addonToggle: return "Addon catalogs"
        case .heroToggle: return "Hero section"
        case .heroCatalog(let id): return home.allRows.first { $0.id == id }.map { prefs.title($0) } ?? id
        case .titleLang: return "Titles"
        case .subLang: return "Subtitle language"
        }
    }

    private func value(_ row: Row) -> String {
        func set(_ s: String) -> String { s.isEmpty ? "not set" : s }
        switch row {
        case .account: return (nuvio.signedIn ? nuvio.email : "Local account") + "  ›"
        case .addons: return "\(AddonStore.shared.addons.count) installed  ›"
        case .catalogs: return "show / hide / reorder  ›"
        case .integrations: return "Jellyfin, Torbox  ›"
        case .theme: return themes.current.name + "  ›"
        case .hero: return "catalogs, hero  ›"
        case .languages: return "Titles, subtitles  ›"
        case .reload: return ""
        case .nuvioEmail: return set(emailInput)
        case .nuvioPass: return passInput.isEmpty ? "not set" : "••••••••"
        case .nuvioSignIn, .nuvioPull, .nuvioSignOut: return ""
        case .torbox: return settings.torboxKey.isEmpty ? "not set" : String(repeating: "•", count: min(settings.torboxKey.count, 16))
        case .jfURL: return set(settings.jellyfinURL)
        case .jfUser: return set(settings.jellyfinUser)
        case .jfPass: return settings.jellyfinPassword.isEmpty ? "not set" : "••••••••"
        case .jfSignIn: return settings.jellyfinToken.isEmpty ? "" : "signed in"
        case .themeOption(let id): return themes.currentId == id ? "✓" : ""
        case .builtinToggle: return prefs.builtinEnabled ? "On" : "Off"
        case .addonToggle: return prefs.addonCatalogsEnabled ? "On" : "Off"
        case .heroToggle: return prefs.heroEnabled ? "On" : "Off"
        case .heroCatalog(let id): return prefs.heroIds.contains(id) ? "✓" : ""
        case .titleLang: return settings.titleLang == "english" ? "English" : "Original"
        case .subLang: return Subtitles.languages.first { $0.0 == settings.subtitleLang }?.1 ?? "English"
        }
    }

    private func current(_ row: Row) -> String {
        switch row {
        case .torbox: return settings.torboxKey
        case .jfURL: return settings.jellyfinURL
        case .jfUser: return settings.jellyfinUser
        case .jfPass: return settings.jellyfinPassword
        case .nuvioEmail: return emailInput
        case .nuvioPass: return passInput
        default: return ""
        }
    }

    private func rowView(_ row: Row, selected: Bool) -> some View {
        HStack {
            Text(title(row))
                .font(.system(size: 32 * u, weight: .semibold))
                .foregroundColor(.white)
                .lineLimit(1)
            Spacer()
            Text(value(row))
                .font(.system(size: 28 * u))
                .foregroundColor(.white.opacity(0.7))
                .lineLimit(1)
        }
        .padding(.horizontal, 30 * u)
        .padding(.vertical, 20 * u)
        .background(RoundedRectangle(cornerRadius: 16 * u).fill(Color.white.opacity(selected ? 0.22 : 0.07)))
        .overlay(RoundedRectangle(cornerRadius: 16 * u).stroke(Color.white, lineWidth: selected ? 4 * u : 0))
    }

    // MARK: Input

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
            if pages.count > 1 { pages.removeLast(); index = 0; status = "" }
            else { SettingsScreen.saved = nil; app.pop() }
        case .up: index = max(index - 1, 0)
        case .down: index = min(index + 1, rows.count - 1)
        case .a: if rows.indices.contains(index) { activate(rows[index]) }
        default: break
        }
    }

    private func open(_ p: Page) { pages.append(p); index = 0; status = "" }

    private func activate(_ row: Row) {
        switch row {
        case .account: open(.account)
        case .integrations: open(.integrations)
        case .theme: open(.theme)
        case .hero: open(.hero)
        case .languages: open(.languages)
        case .addons: app.push(.addons)
        case .catalogs: app.push(.catalogs)
        case .reload: confirmReload = true
        case .nuvioEmail, .nuvioPass, .torbox, .jfURL, .jfUser, .jfPass:
            editing = row
            keyboard = KeyboardModel(title: title(row), text: current(row), secure: row == .jfPass || row == .nuvioPass)
        case .nuvioSignIn:
            guard !busy, !emailInput.isEmpty, !passInput.isEmpty else { status = "Enter your email and password first"; return }
            busy = true; status = "Signing in…"
            Task {
                let error = await nuvio.signInAndPull(email: emailInput, password: passInput)
                await MainActor.run {
                    busy = false
                    passInput = ""
                    status = error ?? "Signed in — addons pulled"
                    index = 0
                }
                if error == nil { await HomeModel.shared.reload() }
            }
        case .nuvioPull:
            guard !busy else { return }
            busy = true; status = "Pulling addons…"
            Task {
                let list = await nuvio.profiles() ?? []
                let sel = list.first { $0.id == nuvio.profileIndex } ?? list.first
                let target = (sel?.usesPrimaryAddons ?? false) ? 1 : (sel?.id ?? 1)
                let addons = await nuvio.addons(profile: target)
                await MainActor.run {
                    busy = false
                    if let addons, !addons.isEmpty { AddonStore.shared.addons = addons; status = "Pulled \(addons.count) addons" }
                    else { status = "Couldn't load addons" }
                }
                if let addons, !addons.isEmpty { await HomeModel.shared.reload() }
            }
        case .nuvioSignOut:
            nuvio.signOut()
            status = "Signed out"
            index = 0
        case .jfSignIn:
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
        case .themeOption(let id): themes.currentId = id
        case .builtinToggle: prefs.builtinEnabled.toggle(); Task { await home.reload() }
        case .addonToggle: prefs.addonCatalogsEnabled.toggle(); Task { await home.reload() }
        case .heroToggle: prefs.heroEnabled.toggle()
        case .heroCatalog(let id): prefs.toggleHero(id)
        case .titleLang:
            settings.titleLang = settings.titleLang == "english" ? "original" : "english"
            home.retitle()
            home.resolveTitles()
        case .subLang:
            let codes = Subtitles.languages.map { $0.0 }
            let next = ((codes.firstIndex(of: settings.subtitleLang) ?? 0) + 1) % codes.count
            settings.subtitleLang = codes[next]
        }
    }

    private func commit(_ row: Row, _ text: String) {
        let clean = text.trimmingCharacters(in: .whitespacesAndNewlines)
        switch row {
        case .torbox: settings.torboxKey = clean
        case .jfURL: settings.jellyfinURL = clean; settings.jellyfinToken = ""
        case .jfUser: settings.jellyfinUser = clean; settings.jellyfinToken = ""
        case .jfPass: settings.jellyfinPassword = text; settings.jellyfinToken = ""
        case .nuvioEmail: emailInput = clean
        case .nuvioPass: passInput = text
        default: break
        }
    }
}
