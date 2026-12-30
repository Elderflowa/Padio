import SwiftUI
import UniformTypeIdentifiers

// MARK: - Menu building blocks

struct SettingsCard<Content: View>: View {
    @ViewBuilder var content: Content
    var body: some View {
        VStack(spacing: 0) { content }
            .background(RoundedRectangle(cornerRadius: 26).fill(Theme.card))
    }
}

struct SettingsRowLabel: View {
    let icon: String
    let title: String
    let subtitle: String
    var body: some View {
        HStack(spacing: 16) {
            Image(systemName: icon)
                .font(.system(size: 20, weight: .semibold))
                .foregroundColor(Theme.accent)
                .frame(width: 46, height: 46)
                .background(RoundedRectangle(cornerRadius: 14).fill(Theme.accent.opacity(0.18)))
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.system(size: 18, weight: .semibold)).foregroundColor(.white)
                Text(subtitle).font(.system(size: 14)).foregroundColor(.white.opacity(0.55)).multilineTextAlignment(.leading)
            }
            Spacer()
            Image(systemName: "chevron.right").font(.system(size: 13, weight: .semibold)).foregroundColor(.white.opacity(0.3))
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
        .contentShape(Rectangle())
    }
}

private extension View {
    func settingsPage() -> some View {
        self.scrollContentBackground(.hidden).background(Theme.bg.ignoresSafeArea())
    }
}

// MARK: - Main menu

struct PhoneSettings: View {
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 18) {
                    SettingsCard {
                        NavigationLink { AddonsSettings() } label: {
                            SettingsRowLabel(icon: "puzzlepiece.extension.fill", title: "Addons", subtitle: "Stremio addons, home rows and names")
                        }
                        Divider().padding(.leading, 78)
                        NavigationLink { IntegrationsSettings() } label: {
                            SettingsRowLabel(icon: "link", title: "Integrations", subtitle: "Jellyfin and Torbox")
                        }
                    }
                    SettingsCard {
                        NavigationLink { GeneralSettings() } label: {
                            SettingsRowLabel(icon: "slider.horizontal.3", title: "General", subtitle: "Home layout, theme and reload")
                        }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 8)
            }
            .background(Theme.bg.ignoresSafeArea())
            .navigationTitle("Settings")
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Addons

struct AddonsSettings: View {
    @ObservedObject private var addons = AddonStore.shared
    @ObservedObject private var prefs = CatalogPrefs.shared
    @ObservedObject private var home = HomeModel.shared
    @State private var newAddon = ""
    @State private var status = ""
    @State private var importing = false
    @State private var exportURL: URL?
    @State private var editMode: EditMode = .inactive
    @State private var renaming: HomeRow?
    @State private var renameText = ""

    var body: some View {
        Form {
            Section(header: Text("Backup"), footer: Text("Import a Nuvio or Padio backup. Export saves your addons, home row names, order, visibility and hero choices.")) {
                Button("Import from file (.json)") { importing = true }
                Button("Import from clipboard") {
                    if let text = UIPasteboard.general.string, let data = text.data(using: .utf8) {
                        status = addons.importJSON(data)
                        Task { await home.reload() }
                    } else { status = "Clipboard is empty" }
                }
                Button("Export backup") {
                    guard let data = addons.exportJSON() else { status = "Couldn't build the export"; return }
                    let url = FileManager.default.temporaryDirectory.appendingPathComponent("padio-backup.json")
                    do { try data.write(to: url); exportURL = url } catch { status = error.localizedDescription }
                }
                if !status.isEmpty { Text(status).font(.footnote).foregroundColor(.secondary) }
            }
            .listRowBackground(Theme.card)
            Section(header: Text("Installed addons"), footer: Text("Earlier addons are asked first. Tap Edit (top right) to reorder or delete addons and home rows.")) {
                ForEach($addons.addons) { $addon in
                    Toggle(isOn: $addon.enabled) {
                        VStack(alignment: .leading) {
                            Text(addon.name)
                            Text(addon.url).font(.caption2).foregroundColor(.secondary).lineLimit(1)
                        }
                    }
                }
                .onMove { addons.addons.move(fromOffsets: $0, toOffset: $1) }
                .onDelete { addons.addons.remove(atOffsets: $0) }
                .listRowBackground(Theme.card)
                TextField("Addon URL (manifest or stremio://)", text: $newAddon)
                    .textInputAutocapitalization(.never).autocorrectionDisabled().keyboardType(.URL)
                    .listRowBackground(Theme.card)
                Button("Add addon") {
                    let url = newAddon
                    status = "Adding…"
                    Task {
                        let error = await addons.add(url)
                        status = error ?? "Added"
                        if error == nil { newAddon = ""; await home.reload() }
                    }
                }
                .disabled(newAddon.trimmingCharacters(in: .whitespaces).isEmpty)
                .listRowBackground(Theme.card)
            }
            Section(header: Text("Home rows"), footer: Text("Switch rows off, drag to reorder (Edit) or tap the pencil to rename. Names show on the phone and the monitor.")) {
                ForEach(prefs.ordered(home.allRows)) { row in
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(prefs.title(row))
                            if prefs.title(row) != row.title {
                                Text(row.title).font(.caption2).foregroundColor(.secondary)
                            }
                        }
                        Spacer()
                        Button {
                            renameText = prefs.names[row.id] ?? row.title
                            renaming = row
                        } label: { Image(systemName: "pencil") }
                            .buttonStyle(.borderless)
                        Toggle("", isOn: Binding(
                            get: { !prefs.hidden.contains(row.id) },
                            set: { _ in prefs.toggle(row.id); home.applyPrefs() }
                        )).labelsHidden()
                    }
                }
                .onMove { source, destination in
                    var ids = prefs.ordered(home.allRows).map { $0.id }
                    ids.move(fromOffsets: source, toOffset: destination)
                    prefs.order = ids
                    home.applyPrefs()
                }
                .listRowBackground(Theme.card)
            }
        }
        .settingsPage()
        .environment(\.editMode, $editMode)
        .navigationTitle("Addons")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button(editMode.isEditing ? "Done" : "Edit") {
                    withAnimation { editMode = editMode.isEditing ? .inactive : .active }
                }
            }
        }
        .alert("Rename row", isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } })) {
            TextField("Name", text: $renameText)
            Button("Save") {
                if let row = renaming { prefs.rename(row.id, to: renameText); home.applyPrefs() }
                renaming = nil
            }
            Button("Reset") {
                if let row = renaming { prefs.rename(row.id, to: ""); home.applyPrefs() }
                renaming = nil
            }
            Button("Cancel", role: .cancel) { renaming = nil }
        }
        .sheet(isPresented: Binding(get: { exportURL != nil }, set: { if !$0 { exportURL = nil } })) {
            if let exportURL { ActivityView(items: [exportURL]) }
        }
        .sheet(isPresented: $importing) {
            CopyDocumentPicker { url in
                importing = false
                guard let url else { return }
                if let data = try? Data(contentsOf: url) {
                    status = addons.importJSON(data)
                    Task { await home.reload() }
                } else { status = "Couldn't read that file" }
            }
            .ignoresSafeArea()
        }
    }
}

// MARK: - Integrations

struct IntegrationsSettings: View {
    @ObservedObject private var settings = Settings.shared
    @ObservedObject private var home = HomeModel.shared
    @State private var status = ""
    @State private var busy = false

    var body: some View {
        Form {
            Section(header: Text("Jellyfin")) {
                TextField("Server (http://192.168.1.10:8096)", text: $settings.jellyfinURL)
                    .textInputAutocapitalization(.never).autocorrectionDisabled().keyboardType(.URL)
                TextField("Username", text: $settings.jellyfinUser)
                    .textInputAutocapitalization(.never).autocorrectionDisabled()
                SecureField("Password", text: $settings.jellyfinPassword)
                Button(busy ? "Signing in…" : "Sign in") {
                    busy = true
                    settings.jellyfinToken = ""
                    Task {
                        let error = await JellyfinClient.signIn()
                        status = error ?? "Signed in"
                        busy = false
                        if error == nil { await home.reload() }
                    }
                }
                .disabled(busy || !settings.jellyfinConfigured)
                if !status.isEmpty { Text(status).font(.footnote).foregroundColor(.secondary) }
            }
            .listRowBackground(Theme.card)
            Section(header: Text("Torbox")) {
                SecureField("Torbox API key", text: $settings.torboxKey)
                    .textInputAutocapitalization(.never).autocorrectionDisabled()
            }
            .listRowBackground(Theme.card)
            NuvioAccountSection()
        }
        .settingsPage()
        .navigationTitle("Integrations")
        .navigationBarTitleDisplayMode(.inline)
    }
}

// MARK: - General

struct GeneralSettings: View {
    @ObservedObject private var home = HomeModel.shared
    @State private var confirmReload = false
    @State private var castPicker = false
    @ObservedObject private var cast = CastManager.shared

    var body: some View {
        ScrollView {
            VStack(spacing: 18) {
                SettingsCard {
                    NavigationLink { HomeLayoutSettings() } label: {
                        SettingsRowLabel(icon: "rectangle.3.group.fill", title: "Home Layout", subtitle: "Hero banner and its catalogs")
                    }
                    Divider().padding(.leading, 78)
                    NavigationLink { SubtitleSettings() } label: {
                        SettingsRowLabel(icon: "captions.bubble.fill", title: "Subtitles", subtitle: Subtitles.languages.first { $0.0 == Settings.shared.subtitleLang }?.1 ?? "English")
                    }
                    Divider().padding(.leading, 78)
                    Button { castPicker = true } label: {
                        SettingsRowLabel(icon: "tv.and.mediabox", title: "Cast to device", subtitle: cast.connectedName.map { "Connected to \($0)" } ?? "Find a Chromecast")
                    }
                    Divider().padding(.leading, 78)
                    NavigationLink { ThemeSettings() } label: {
                        SettingsRowLabel(icon: "paintpalette.fill", title: "Theme", subtitle: "Colors for the whole app")
                    }
                    Divider().padding(.leading, 78)
                    Button { confirmReload = true } label: {
                        SettingsRowLabel(icon: "arrow.clockwise", title: "Reload catalogs", subtitle: home.loading ? "Loading…" : "Fetch everything again")
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
        }
        .background(Theme.bg.ignoresSafeArea())
        .navigationTitle("General")
        .navigationBarTitleDisplayMode(.inline)
        .buttonStyle(.plain)
        .sheet(isPresented: $castPicker) { CastPickerSheet() }
        .confirmationDialog("Reload all catalogs?", isPresented: $confirmReload, titleVisibility: .visible) {
            Button("Reload", role: .destructive) { Task { await home.reload() } }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Every row is fetched again.")
        }
    }
}

struct HomeLayoutSettings: View {
    @ObservedObject private var prefs = CatalogPrefs.shared
    @ObservedObject private var home = HomeModel.shared

    var body: some View {
        Form {
            Section(footer: Text("The hero banner shows at the top of Browse on the phone. The monitor layout isn't affected.")) {
                Toggle("Hero section", isOn: $prefs.heroEnabled)
            }
            .listRowBackground(Theme.card)
            if prefs.heroEnabled {
                Section(header: Text("Hero catalogs"), footer: Text("Pick up to two. Picking a third replaces the oldest.")) {
                    if home.allRows.isEmpty { Text("No catalogs loaded yet").foregroundColor(.secondary) }
                    ForEach(home.allRows) { row in
                        Button {
                            prefs.toggleHero(row.id)
                        } label: {
                            HStack {
                                Text(prefs.title(row)).foregroundColor(.white)
                                Spacer()
                                if prefs.heroIds.contains(row.id) {
                                    Image(systemName: "checkmark.circle.fill").foregroundColor(Theme.accent)
                                } else {
                                    Image(systemName: "circle").foregroundColor(.white.opacity(0.3))
                                }
                            }
                        }
                    }
                }
                .listRowBackground(Theme.card)
            }
        }
        .settingsPage()
        .navigationTitle("Home Layout")
        .navigationBarTitleDisplayMode(.inline)
    }
}

struct ThemeSettings: View {
    @ObservedObject private var themes = ThemeStore.shared

    var body: some View {
        ScrollView {
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 14), GridItem(.flexible(), spacing: 14)], spacing: 14) {
                ForEach(AppTheme.all) { theme in
                    Button { themes.currentId = theme.id } label: {
                        VStack(alignment: .leading, spacing: 10) {
                            HStack(spacing: 6) {
                                Circle().fill(theme.accent).frame(width: 22, height: 22)
                                RoundedRectangle(cornerRadius: 6).fill(theme.card).frame(width: 40, height: 22)
                                Spacer()
                                if themes.currentId == theme.id {
                                    Image(systemName: "checkmark.circle.fill").foregroundColor(theme.accent)
                                }
                            }
                            Text(theme.name).font(.headline).foregroundColor(.white)
                        }
                        .padding(14)
                        .background(RoundedRectangle(cornerRadius: 18).fill(theme.bg))
                        .overlay(RoundedRectangle(cornerRadius: 18)
                            .stroke(themes.currentId == theme.id ? theme.accent : Color.white.opacity(0.12), lineWidth: 2))
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(16)
        }
        .background(Theme.bg.ignoresSafeArea())
        .navigationTitle("Theme")
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// File picker that copies the chosen file into the app's sandbox, so it works in sideloaded builds
/// (no security-scoped access needed).
struct CopyDocumentPicker: UIViewControllerRepresentable {
    let onPick: (URL?) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(onPick) }

    func makeUIViewController(context: Context) -> UIDocumentPickerViewController {
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: [.json, .plainText, .data], asCopy: true)
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ controller: UIDocumentPickerViewController, context: Context) {}

    final class Coordinator: NSObject, UIDocumentPickerDelegate {
        let onPick: (URL?) -> Void
        init(_ onPick: @escaping (URL?) -> Void) { self.onPick = onPick }
        func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) { onPick(urls.first) }
        func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) { onPick(nil) }
    }
}

struct ActivityView: UIViewControllerRepresentable {
    let items: [Any]
    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }
    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}

struct SubtitleSettings: View {
    @ObservedObject private var settings = Settings.shared

    var body: some View {
        Form {
            Section(footer: Text("Subtitles from your addons (like OpenSubtitles) in this language turn on automatically when playing and casting. You can switch tracks in the player.")) {
                ForEach(Subtitles.languages, id: \.0) { code, name in
                    Button {
                        settings.subtitleLang = code
                    } label: {
                        HStack {
                            Text(name).foregroundColor(.white)
                            Spacer()
                            if settings.subtitleLang == code { Image(systemName: "checkmark").foregroundColor(Theme.accent) }
                        }
                    }
                }
            }
            .listRowBackground(Theme.card)
        }
        .settingsPage()
        .navigationTitle("Subtitles")
        .navigationBarTitleDisplayMode(.inline)
    }
}


// MARK: - Nuvio account

struct NuvioAccountSection: View {
    @ObservedObject private var nuvio = NuvioAccount.shared
    @ObservedObject private var store = AddonStore.shared
    @State private var email = ""
    @State private var password = ""
    @State private var profiles: [NuvioAccount.Profile] = []
    @State private var status = ""
    @State private var busy = false
    @State private var confirmPush = false

    var body: some View {
        Section(header: Text("Nuvio account"),
                footer: Text("Sign in with your Nuvio account to sync addons. Pull replaces your Padio addons; push replaces the ones on your account.")) {
            if nuvio.signedIn {
                Text(nuvio.email).foregroundColor(.secondary)
                if profiles.count > 1 {
                    Picker("Profile", selection: $nuvio.profileIndex) {
                        ForEach(profiles) { Text($0.name).tag($0.id) }
                    }
                }
                Button("Pull addons from Nuvio") { run { await pull() } }.disabled(busy)
                Button("Push addons to Nuvio") { confirmPush = true }.disabled(busy)
                Button("Sign out", role: .destructive) { nuvio.signOut(); profiles = []; status = "" }
            } else {
                TextField("Email", text: $email)
                    .textInputAutocapitalization(.never).autocorrectionDisabled().keyboardType(.emailAddress)
                SecureField("Password", text: $password)
                Button(busy ? "Signing in…" : "Sign in") {
                    run {
                        if let e = await nuvio.signIn(email: email, password: password) { status = e; return }
                        password = ""
                        profiles = await nuvio.profiles() ?? []
                        await pull()
                    }
                }.disabled(busy || email.isEmpty || password.isEmpty)
            }
            if !status.isEmpty { Text(status).font(.footnote).foregroundColor(.secondary) }
        }
        .listRowBackground(Theme.card)
        .task { if nuvio.signedIn && profiles.isEmpty { profiles = await nuvio.profiles() ?? [] } }
        .alert("Replace addons on your Nuvio account?", isPresented: $confirmPush) {
            Button("Cancel", role: .cancel) {}
            Button("Push", role: .destructive) {
                run {
                    let p = effectiveProfile()
                    status = await nuvio.pushAddons(store.addons, profile: p) ?? "Pushed \(store.addons.count) addons"
                }
            }
        } message: { Text("Addons on Nuvio that aren't in Padio will be removed.") }
    }

    private func effectiveProfile() -> Int {
        let sel = profiles.first { $0.id == nuvio.profileIndex }
        return (sel?.usesPrimaryAddons ?? false) ? 1 : nuvio.profileIndex
    }

    private func pull() async {
        guard let list = await nuvio.addons(profile: effectiveProfile()) else { status = "Couldn't load addons"; return }
        if list.isEmpty { status = "No addons on this profile"; return }
        await MainActor.run { store.addons = list }
        status = "Pulled \(list.count) addons"
        await HomeModel.shared.reload()
    }

    private func run(_ work: @escaping () async -> Void) {
        busy = true
        Task { await work(); busy = false }
    }
}
