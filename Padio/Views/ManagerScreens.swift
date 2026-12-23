import SwiftUI

/// Add / remove / reorder Stremio addons.
struct AddonsScreen: View {
    @EnvironmentObject var app: AppState
    @ObservedObject private var store = AddonStore.shared
    @Environment(\.u) private var u
    @State private var index = 0          // 0 = "Add addon", then the addons
    @State private var keyboard: KeyboardModel?
    @State private var status = ""
    @State private var dirty = false

    var body: some View {
        ZStack {
            Color(white: 0.05).ignoresSafeArea()
            VStack(alignment: .leading, spacing: 14 * u) {
                Text("Addons").font(.system(size: 64 * u, weight: .bold)).foregroundColor(.white)
                Text("Stremio addons provide catalogs, metadata and streams. Earlier addons are asked first.")
                    .font(.system(size: 24 * u)).foregroundColor(.white.opacity(0.6))
                ScrollViewReader { proxy in
                    ScrollView(.vertical, showsIndicators: false) {
                        VStack(spacing: 12 * u) {
                            row(title: "＋  Add addon by URL", detail: nil, on: nil, selected: index == 0 && keyboard == nil).id(0)
                            ForEach(Array(store.addons.enumerated()), id: \.offset) { i, addon in
                                row(title: addon.name, detail: addon.url, on: addon.enabled, selected: index == i + 1 && keyboard == nil)
                                    .id(i + 1)
                            }
                        }
                        .padding(.vertical, 10 * u)
                    }
                    .onChange(of: index) { value in withAnimation(.easeOut(duration: 0.15)) { proxy.scrollTo(value, anchor: .center) } }
                }
                if !status.isEmpty {
                    Text(status).font(.system(size: 26 * u)).foregroundColor(.white.opacity(0.85))
                }
                HintBar(items: [("A", Theme.green, "Toggle / add"), ("X", Theme.blue, "Remove"),
                                ("LB RB", nil, "Move up/down"), ("Y", Theme.yellow, "Add"), ("B", Theme.red, "Back")])
            }
            .padding(.horizontal, 120 * u)
            .padding(.vertical, 60 * u)
            .frame(maxWidth: .infinity, alignment: .leading)

            if let keyboard {
                VStack { Spacer(); KeyboardView(model: keyboard).padding(.bottom, 30 * u) }
            }
        }
        .onReceive(app.input) { handle($0) }
    }

    private func row(title: String, detail: String?, on: Bool?, selected: Bool) -> some View {
        HStack(spacing: 20 * u) {
            VStack(alignment: .leading, spacing: 4 * u) {
                Text(title).font(.system(size: 32 * u, weight: .semibold)).foregroundColor(.white).lineLimit(1)
                if let detail {
                    Text(detail).font(.system(size: 21 * u)).foregroundColor(.white.opacity(0.55)).lineLimit(1)
                }
            }
            Spacer()
            if let on {
                Text(on ? "ON" : "OFF")
                    .font(.system(size: 24 * u, weight: .heavy))
                    .foregroundColor(on ? .black : .white)
                    .padding(.horizontal, 20 * u).padding(.vertical, 8 * u)
                    .background(Capsule().fill(on ? Theme.green : Color.white.opacity(0.2)))
            }
        }
        .padding(.horizontal, 28 * u).padding(.vertical, 18 * u)
        .background(RoundedRectangle(cornerRadius: 16 * u).fill(Color.white.opacity(selected ? 0.22 : 0.07)))
        .overlay(RoundedRectangle(cornerRadius: 16 * u).stroke(Color.white, lineWidth: selected ? 4 * u : 0))
    }

    private func openKeyboard() {
        keyboard = KeyboardModel(title: "Addon URL (manifest or stremio:// link)", text: "https://", secure: false)
    }

    private func handle(_ action: PadAction) {
        if let keyboard {
            switch keyboard.handle(action) {
            case .done:
                let text = keyboard.text
                self.keyboard = nil
                status = "Adding…"
                Task {
                    let error = await store.add(text)
                    status = error ?? "Addon added"
                    if error == nil { dirty = true; index = store.addons.count }
                }
            case .cancel: self.keyboard = nil
            case .none: break
            }
            return
        }
        switch action {
        case .b:
            if dirty { Task { await HomeModel.shared.reload() } }
            app.pop()
        case .up: index = max(index - 1, 0)
        case .down: index = min(index + 1, store.addons.count)
        case .y: openKeyboard()
        case .a:
            if index == 0 { openKeyboard() } else { store.toggle(at: index - 1); dirty = true }
        case .x:
            guard index > 0 else { return }
            store.remove(at: index - 1)
            index = min(index, store.addons.count)
            dirty = true
        case .lb:
            if index > 0 { index = store.move(index - 1, by: -1) + 1; dirty = true }
        case .rb:
            if index > 0 { index = store.move(index - 1, by: 1) + 1; dirty = true }
        default: break
        }
    }
}

/// Show / hide / reorder home rows.
struct CatalogsScreen: View {
    @EnvironmentObject var app: AppState
    @ObservedObject private var prefs = CatalogPrefs.shared
    @ObservedObject private var home = HomeModel.shared
    @Environment(\.u) private var u
    @State private var index = 0

    private var rows: [HomeRow] { prefs.ordered(home.allRows) }

    var body: some View {
        ZStack {
            Color(white: 0.05).ignoresSafeArea()
            VStack(alignment: .leading, spacing: 14 * u) {
                Text("Home rows").font(.system(size: 64 * u, weight: .bold)).foregroundColor(.white)
                if rows.isEmpty {
                    Text("No rows loaded yet. Go back and reload.").font(.system(size: 28 * u)).foregroundColor(.white.opacity(0.7))
                }
                ScrollViewReader { proxy in
                    ScrollView(.vertical, showsIndicators: false) {
                        VStack(spacing: 12 * u) {
                            ForEach(Array(rows.enumerated()), id: \.offset) { i, row in
                                HStack {
                                    Text(row.title).font(.system(size: 30 * u, weight: .semibold)).foregroundColor(.white).lineLimit(1)
                                    Spacer()
                                    let visible = !prefs.hidden.contains(row.id)
                                    Text(visible ? "SHOWN" : "HIDDEN")
                                        .font(.system(size: 22 * u, weight: .heavy))
                                        .foregroundColor(visible ? .black : .white)
                                        .padding(.horizontal, 18 * u).padding(.vertical, 7 * u)
                                        .background(Capsule().fill(visible ? Theme.green : Color.white.opacity(0.2)))
                                }
                                .padding(.horizontal, 28 * u).padding(.vertical, 18 * u)
                                .background(RoundedRectangle(cornerRadius: 16 * u).fill(Color.white.opacity(i == index ? 0.22 : 0.07)))
                                .overlay(RoundedRectangle(cornerRadius: 16 * u).stroke(Color.white, lineWidth: i == index ? 4 * u : 0))
                                .id(i)
                            }
                        }
                        .padding(.vertical, 10 * u)
                    }
                    .onChange(of: index) { value in withAnimation(.easeOut(duration: 0.15)) { proxy.scrollTo(value, anchor: .center) } }
                }
                HintBar(items: [("A", Theme.green, "Show / hide"), ("LB RB", nil, "Move up/down"),
                                ("D-pad ▲▼", nil, "Select"), ("B", Theme.red, "Back")])
            }
            .padding(.horizontal, 120 * u)
            .padding(.vertical, 60 * u)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .onReceive(app.input) { handle($0) }
    }

    private func handle(_ action: PadAction) {
        switch action {
        case .b:
            home.applyPrefs()
            app.pop()
        case .up: index = max(index - 1, 0)
        case .down: index = min(index + 1, max(rows.count - 1, 0))
        case .a:
            guard rows.indices.contains(index) else { return }
            prefs.toggle(rows[index].id)
        case .lb, .rb:
            guard rows.indices.contains(index) else { return }
            let delta = action == .lb ? -1 : 1
            prefs.move(rows[index].id, by: delta, in: home.allRows)
            index = min(max(index + delta, 0), rows.count - 1)
        default: break
        }
    }
}

/// Search across addons and Jellyfin with the on-screen keyboard.
struct SearchScreen: View {
    @EnvironmentObject var app: AppState
    @Environment(\.u) private var u
    @State private var keyboard: KeyboardModel? = KeyboardModel(title: "Search movies and series", text: "", secure: false)
    @State private var query = ""
    @State private var results: [MediaItem] = []
    @State private var searching = false
    @State private var index = 0
    private let columns = 6

    var body: some View {
        ZStack {
            Color(white: 0.05).ignoresSafeArea()
            VStack(alignment: .leading, spacing: 16 * u) {
                Text(query.isEmpty ? "Search" : "Results for “\(query)”")
                    .font(.system(size: 56 * u, weight: .bold)).foregroundColor(.white).lineLimit(1)
                if searching {
                    Text("Searching…").font(.system(size: 30 * u)).foregroundColor(.white.opacity(0.7))
                } else if results.isEmpty && !query.isEmpty {
                    Text("Nothing found.").font(.system(size: 30 * u)).foregroundColor(.white.opacity(0.7))
                }
                ScrollViewReader { proxy in
                    ScrollView(.vertical, showsIndicators: false) {
                        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 24 * u), count: columns), spacing: 30 * u) {
                            ForEach(Array(results.enumerated()), id: \.offset) { i, item in
                                VStack(spacing: 8 * u) {
                                    PosterCard(item: item, selected: i == index && keyboard == nil)
                                    Text(item.name).font(.system(size: 22 * u)).foregroundColor(.white.opacity(0.85)).lineLimit(1)
                                }
                                .id(i)
                            }
                        }
                        .padding(.vertical, 24 * u).padding(.horizontal, 10 * u)
                    }
                    .onChange(of: index) { value in withAnimation(.easeOut(duration: 0.15)) { proxy.scrollTo(value, anchor: .center) } }
                }
                HintBar(items: [("A", Theme.green, "Open"), ("Y", Theme.yellow, "New search"), ("B", Theme.red, "Back"), ("D-pad", nil, "Move")])
            }
            .padding(.horizontal, 100 * u).padding(.vertical, 50 * u)

            if let keyboard {
                VStack { Spacer(); KeyboardView(model: keyboard).padding(.bottom, 30 * u) }
            }
        }
        .onReceive(app.input) { handle($0) }
    }

    private func runSearch(_ text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        query = trimmed
        searching = true
        results = []
        index = 0
        Task {
            async let jf = JellyfinClient.search(trimmed)
            async let addons = AddonClient.search(trimmed)
            let combined = await jf + addons
            await MainActor.run {
                results = combined
                searching = false
            }
        }
    }

    private func handle(_ action: PadAction) {
        if let keyboard {
            switch keyboard.handle(action) {
            case .done:
                let text = keyboard.text
                self.keyboard = nil
                runSearch(text)
            case .cancel:
                self.keyboard = nil
                if results.isEmpty { app.pop() }
            case .none: break
            }
            return
        }
        switch action {
        case .b: app.pop()
        case .y: keyboard = KeyboardModel(title: "Search movies and series", text: query, secure: false)
        case .left: index = max(index - 1, 0)
        case .right: index = min(index + 1, max(results.count - 1, 0))
        case .up: index = max(index - columns, 0)
        case .down: index = min(index + columns, max(results.count - 1, 0))
        case .a:
            if results.indices.contains(index) { app.push(.detail(results[index])) }
        default: break
        }
    }
}
