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
    @ObservedObject private var nuvio = NuvioAccount.shared
    @ObservedObject private var settings = Settings.shared
    @ObservedObject private var home = HomeModel.shared
    @ObservedObject private var cast = CastManager.shared
    @ObservedObject private var themes = ThemeStore.shared
    @State private var confirmReload = false
    @State private var castPicker = false

    private func header(_ text: String) -> some View {
        Text(text.uppercased())
            .font(.system(size: 12, weight: .semibold))
            .foregroundColor(.white.opacity(0.45))
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.leading, 6)
            .padding(.bottom, -10)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 22) {
                    SettingsCard {
                        NavigationLink { NuvioAccountSettings() } label: {
                            SettingsRowLabel(icon: "person.crop.circle.fill", title: "Account",
                                             subtitle: nuvio.signedIn ? nuvio.email : "Local account · sign in to sync")
                        }
                    }
                    header("Content")
                    SettingsCard {
                        NavigationLink { AddonsSettings() } label: {
                            SettingsRowLabel(icon: "puzzlepiece.extension.fill", title: "Addons", subtitle: "\(AddonStore.shared.addons.count) installed")
                        }
                        Divider().padding(.leading, 78)
                        NavigationLink { HomeRowsSettings() } label: {
                            SettingsRowLabel(icon: "list.bullet.rectangle.fill", title: "Home rows", subtitle: "Show, hide, reorder and rename")
                        }
                        Divider().padding(.leading, 78)
                        NavigationLink { IntegrationsSettings() } label: {
                            SettingsRowLabel(icon: "link", title: "Integrations", subtitle: "Jellyfin and Torbox")
                        }
                    }
                    header("Customize")
                    SettingsCard {
                        NavigationLink { ThemeSettings() } label: {
                            SettingsRowLabel(icon: "paintpalette.fill", title: "Theme", subtitle: themes.current.name)
                        }
                        Divider().padding(.leading, 78)
                        NavigationLink { HomeLayoutSettings() } label: {
                            SettingsRowLabel(icon: "rectangle.3.group.fill", title: "Home layout", subtitle: "Catalogs and hero banner")
                        }
                        Divider().padding(.leading, 78)
                        NavigationLink { LanguageSettings() } label: {
                            SettingsRowLabel(icon: "globe", title: "Languages", subtitle: "Titles and subtitles")
                        }
                    }
                    header("Tools")
                    SettingsCard {
                        Button { castPicker = true } label: {
                            SettingsRowLabel(icon: "tv.and.mediabox", title: "Cast to device", subtitle: cast.connectedName.map { "Connected to \($0)" } ?? "Find a Chromecast")
                        }
                        Divider().padding(.leading, 78)
                        NavigationLink { BackupSettings() } label: {
                            SettingsRowLabel(icon: "externaldrive.fill", title: "Backup", subtitle: "Import and export")
                        }
                        Divider().padding(.leading, 78)
                        Button { confirmReload = true } label: {
                            SettingsRowLabel(icon: "arrow.clockwise", title: "Reload catalogs", subtitle: home.loading ? "Loading…" : "Fetch everything again")
                        }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 8)
                .padding(.bottom, 24)
            }
            .background(Theme.bg.ignoresSafeArea())
            .navigationTitle("Settings")
        }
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

// MARK: - Addons

struct AddonsSettings: View {
    @ObservedObject private var addons = AddonStore.shared
    @ObservedObject private var home = HomeModel.shared
    @State private var newAddon = ""
    @State private var status = ""
    @State private var editMode: EditMode = .inactive

    var body: some View {
        Form {
            Section(header: HStack { Text("INSTALLED ADDONS"); Spacer(); EditButton2(editMode: $editMode) }, footer: Text("Earlier addons are asked first. Tap Edit (top right) to reorder or delete.")) {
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
            }
            Section(header: Text("Add addon")) {
                TextField("Addon URL (manifest or stremio://)", text: $newAddon)
                    .textInputAutocapitalization(.never).autocorrectionDisabled().keyboardType(.URL)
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
                if !status.isEmpty { Text(status).font(.footnote).foregroundColor(.secondary) }
            }
            .listRowBackground(Theme.card)
        }
        .settingsPage()
        .environment(\.editMode, $editMode)
        .navigationTitle("Addons")
        .navigationBarTitleDisplayMode(.inline)
    }
}

struct EditButton2: View {
    @Binding var editMode: EditMode
    var body: some View {
        Button(editMode.isEditing ? "Done" : "Edit") {
            withAnimation { editMode = editMode.isEditing ? .inactive : .active }
        }
        .font(.system(size: 15, weight: .semibold))
        .foregroundColor(Theme.accent)
        .textCase(nil)
    }
}

struct HomeRowsSettings: View {
    @ObservedObject private var prefs = CatalogPrefs.shared
    @ObservedObject private var home = HomeModel.shared
    @ObservedObject private var addons = AddonStore.shared
    @State private var editMode: EditMode = .inactive
    @State private var renaming: HomeRow?
    @State private var renameText = ""

    private enum Group { case builtin, addon, jellyfin }

    private func group(of row: HomeRow) -> Group {
        if row.id.hasPrefix("builtin:") { return .builtin }
        if row.id.hasPrefix("addon:") { return .addon }
        return .jellyfin
    }

    private func rows(_ g: Group) -> [HomeRow] { prefs.ordered(home.allRows).filter { group(of: $0) == g } }

    private func source(_ row: HomeRow) -> String {
        switch group(of: row) {
        case .builtin: return "Built-in"
        case .jellyfin: return "Jellyfin"
        case .addon:
            let url = row.id.dropFirst("addon:".count)
            return addons.addons.first { url.hasPrefix($0.url) }?.name ?? "Addon"
        }
    }

    private func line(_ row: HomeRow) -> String {
        var parts = [prefs.hidden.contains(row.id) ? "Hidden" : "Visible"]
        if prefs.heroEnabled, prefs.heroIds.contains(row.id) { parts.append("Hero source") }
        return parts.joined(separator: " • ")
    }

    private func move(_ g: Group, _ source: IndexSet, _ destination: Int) {
        var ids = rows(g).map { $0.id }
        ids.move(fromOffsets: source, toOffset: destination)
        // Write the group's new order back into the slots it already occupied.
        var all = prefs.ordered(home.allRows).map { $0.id }
        let slots = all.indices.filter { group(of: prefs.ordered(home.allRows)[$0]) == g }
        for (slot, id) in zip(slots, ids) { all[slot] = id }
        prefs.order = all
        home.applyPrefs()
    }

    private func rowView(_ row: HomeRow) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text(prefs.title(row)).font(.system(size: 17, weight: .semibold))
                Text(source(row)).font(.system(size: 14)).foregroundColor(.secondary)
                Text(line(row)).font(.system(size: 13)).foregroundColor(.secondary.opacity(0.8))
            }
            Spacer()
            Button {
                renameText = prefs.names[row.id] ?? row.title
                renaming = row
            } label: { Image(systemName: "pencil").foregroundColor(Theme.accent) }
                .buttonStyle(.borderless)
            Toggle("", isOn: Binding(
                get: { !prefs.hidden.contains(row.id) },
                set: { _ in prefs.toggle(row.id); home.applyPrefs() }
            )).labelsHidden()
        }
        .padding(.vertical, 2)
    }

    @ViewBuilder
    private func section(_ title: String, _ subtitle: String, _ g: Group, master: Binding<Bool>?, first: Bool = false) -> some View {
        let list = rows(g)
        Section(header: HStack { Text(title.uppercased()); Spacer(); if first { EditButton2(editMode: $editMode) } }) {
            if let master {
                Toggle(isOn: master) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(title).font(.system(size: 17, weight: .semibold))
                        Text(subtitle).font(.system(size: 13)).foregroundColor(.secondary)
                    }
                }
                .listRowBackground(Theme.card)
            }
            if master?.wrappedValue ?? true {
                ForEach(list) { row in rowView(row) }
                    .onMove { move(g, $0, $1) }
                    .listRowBackground(Theme.card)
                if list.isEmpty {
                    Text(home.loading ? "Loading…" : "Nothing loaded").foregroundColor(.secondary)
                        .listRowBackground(Theme.card)
                }
            }
        }
    }

    var body: some View {
        Form {
            section("Built-in catalogs", "Top 10, collections, new releases and genres", .builtin,
                    master: Binding(get: { prefs.builtinEnabled },
                                    set: { prefs.builtinEnabled = $0; Task { await home.reload() } }),
                    first: true)
            section("Addon catalogs", "Rows from your installed addons", .addon,
                    master: Binding(get: { prefs.addonCatalogsEnabled },
                                    set: { prefs.addonCatalogsEnabled = $0; Task { await home.reload() } }))
            if !rows(.jellyfin).isEmpty {
                section("Jellyfin", "", .jellyfin, master: nil)
            }
        }
        .settingsPage()
        .environment(\.editMode, $editMode)
        .navigationTitle("Home rows")
        .navigationBarTitleDisplayMode(.inline)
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
    }
}

struct BackupSettings: View {
    @ObservedObject private var addons = AddonStore.shared
    @ObservedObject private var home = HomeModel.shared
    @State private var status = ""
    @State private var importing = false
    @State private var exportURL: URL?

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
        }
        .settingsPage()
        .navigationTitle("Backup")
        .navigationBarTitleDisplayMode(.inline)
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
            Section(header: HStack(spacing: 8) { JellyfinLogo().frame(width: 22, height: 22); Text("Jellyfin") }) {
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
        }
        .settingsPage()
        .navigationTitle("Integrations")
        .navigationBarTitleDisplayMode(.inline)
    }
}

// MARK: - General

struct HomeLayoutSettings: View {
    @ObservedObject private var prefs = CatalogPrefs.shared
    @ObservedObject private var home = HomeModel.shared

    var body: some View {
        Form {
            Section(header: Text("Catalogs"), footer: Text("Built-in catalogs (Top 10, New, Top Rated and genres) work without any addons. Turn addon catalogs off to quickly see only those.")) {
                Toggle("Built-in catalogs", isOn: Binding(
                    get: { prefs.builtinEnabled },
                    set: { prefs.builtinEnabled = $0; Task { await home.reload() } }))
                Toggle("Addon catalogs", isOn: Binding(
                    get: { prefs.addonCatalogsEnabled },
                    set: { prefs.addonCatalogsEnabled = $0; Task { await home.reload() } }))
            }
            .listRowBackground(Theme.card)
            Section(header: Text("Hero banner"), footer: Text("The hero banner shows at the top of Browse on the phone. The monitor layout isn't affected.")) {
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
                            .contentShape(Rectangle())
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

struct LanguageSettings: View {
    @ObservedObject private var settings = Settings.shared
    @ObservedObject private var home = HomeModel.shared

    var body: some View {
        Form {
            Section(header: Text("Titles"), footer: Text("Some catalogs list titles in romaji or another language. English looks up the English title for each item; Original keeps what the catalog says.")) {
                Picker("Titles", selection: Binding(
                    get: { settings.titleLang },
                    set: { code in
                        settings.titleLang = code
                        home.retitle()
                        home.resolveTitles()
                    }
                )) {
                    Text("English").tag("english")
                    Text("Original (as listed)").tag("original")
                }
                .pickerStyle(.inline)
                .labelsHidden()
            }
            .listRowBackground(Theme.card)
            Section(header: Text("Subtitles"), footer: Text("Subtitles from your addons (like OpenSubtitles) in this language turn on automatically when playing and casting. You can switch tracks in the player.")) {
                Picker("Subtitles", selection: $settings.subtitleLang) {
                    ForEach(Subtitles.languages, id: \.0) { code, name in
                        Text(name).tag(code)
                    }
                }
                .pickerStyle(.inline)
                .labelsHidden()
            }
            .listRowBackground(Theme.card)
        }
        .settingsPage()
        .navigationTitle("Languages")
        .navigationBarTitleDisplayMode(.inline)
    }
}


// MARK: - Nuvio account

struct NuvioAccountSettings: View {
    @ObservedObject private var nuvio = NuvioAccount.shared
    @State private var profile: NuvioAccount.Profile?
    @State private var avatar: URL?
    @State private var stats: NuvioAccount.Stats?

    private func hours(_ seconds: Double) -> String {
        let h = Int(seconds / 3600)
        return h >= 24 ? "\(h / 24)d \(h % 24)h" : (h > 0 ? "\(h)h \(Int(seconds / 60) % 60)m" : "\(Int(seconds / 60))m")
    }

    private func color(_ hex: String?) -> Color {
        guard let hex, hex.hasPrefix("#"), let v = UInt32(hex.dropFirst(), radix: 16) else { return Theme.accent }
        return Color(red: Double((v >> 16) & 255) / 255, green: Double((v >> 8) & 255) / 255, blue: Double(v & 255) / 255)
    }

    private func stat(_ icon: String, _ value: String, _ label: String) -> some View {
        VStack(spacing: 6) {
            Image(systemName: icon).foregroundColor(Theme.accent)
            Text(value).font(.system(size: 24, weight: .bold)).lineLimit(1).minimumScaleFactor(0.6)
            Text(label).font(.caption).foregroundColor(.secondary)
        }
        .frame(maxWidth: .infinity).padding(.vertical, 14)
        .background(RoundedRectangle(cornerRadius: 16).fill(Theme.card))
    }

    var body: some View {
        Form {
            if nuvio.signedIn {
                Section {
                    VStack(spacing: 12) {
                        ZStack {
                            Circle().fill(color(profile?.colorHex))
                            Text(String((profile?.name ?? nuvio.email).prefix(1)).uppercased())
                                .font(.system(size: 44, weight: .bold)).foregroundColor(.white)
                            if let avatar {
                                AsyncImage(url: avatar) { image in
                                    image.resizable().scaledToFill()
                                } placeholder: { Color.clear }
                                .clipShape(Circle())
                            }
                        }
                        .frame(width: 110, height: 110)
                        .overlay(Circle().stroke(Theme.accent.opacity(0.6), lineWidth: 3))
                        Text(profile?.name ?? "Nuvio account").font(.system(size: 28, weight: .bold))
                        Text(nuvio.email).font(.subheadline).foregroundColor(.secondary)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.top, 4)
                }
                .listRowBackground(Color.clear)
                Section {
                    HStack(spacing: 10) {
                        stat("play.fill", stats.map { "\($0.watching)" } ?? "–", "Watching")
                        stat("bookmark.fill", stats.map { "\($0.saved)" } ?? "–", "Saved")
                        stat("checkmark.circle.fill", stats.map { "\($0.watched)" } ?? "–", "Watched")
                    }
                    stat("clock.fill", stats.map { hours($0.watchedSeconds) } ?? "–", "Watch time tracked in your progress")
                }
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets(top: 4, leading: 0, bottom: 4, trailing: 0))
            }
            NuvioAccountSection()
        }
        .settingsPage()
        .navigationTitle(nuvio.signedIn ? "Profile" : "Account")
        .navigationBarTitleDisplayMode(.inline)
        .task(id: "\(nuvio.signedIn)-\(nuvio.profileIndex)") { await load() }
    }

    private func load() async {
        guard nuvio.signedIn else { return }
        let all = await nuvio.profiles() ?? []
        let sel = all.first { $0.id == nuvio.profileIndex } ?? all.first
        profile = sel
        async let st = nuvio.stats(profile: sel?.id ?? nuvio.profileIndex)
        if let sel { avatar = await nuvio.avatar(for: sel) }
        stats = await st
    }
}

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
                footer: Text(nuvio.signedIn
                    ? "Pull replaces your Padio addons; push replaces the ones on your account."
                    : "You're using a local account. Sign in with Nuvio to sync addons.")) {
            if nuvio.signedIn {
                if profiles.count > 1 {
                    Picker("Profile", selection: $nuvio.profileIndex) {
                        ForEach(profiles) { Text($0.name).tag($0.id) }
                    }
                }
                Button("Pull addons from Nuvio") { run { await pull() } }.disabled(busy)
                Button("Push addons to Nuvio") { confirmPush = true }.disabled(busy)
                Button(role: .destructive) { nuvio.signOut(); profiles = []; status = "" } label: {
                    HStack { Spacer(); Text("Log out").fontWeight(.semibold); Spacer() }
                }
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


// MARK: - Jellyfin logo

struct JellyfinLogo: View {
    private struct Tri: Shape {
        func path(in r: CGRect) -> Path {
            var p = Path()
            p.move(to: CGPoint(x: r.midX, y: r.minY))
            p.addLine(to: CGPoint(x: r.maxX, y: r.maxY))
            p.addLine(to: CGPoint(x: r.minX, y: r.maxY))
            p.closeSubpath()
            return p
        }
    }
    var body: some View {
        GeometryReader { g in
            let w = g.size.width
            let grad = LinearGradient(colors: [Color(red: 0.67, green: 0.36, blue: 0.76), Color(red: 0, green: 0.64, blue: 0.86)],
                                      startPoint: .topLeading, endPoint: .bottomTrailing)
            ZStack {
                Tri().fill(grad).padding(w * 0.1)
                    .overlay(Tri().stroke(grad, style: StrokeStyle(lineWidth: w * 0.14, lineJoin: .round)).padding(w * 0.1))
                Tri().fill(Color(red: 0.06, green: 0.07, blue: 0.1)).frame(width: w * 0.42, height: w * 0.42).offset(y: w * 0.1)
            }
        }
        .aspectRatio(1, contentMode: .fit)
    }
}
