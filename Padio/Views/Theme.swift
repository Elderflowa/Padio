import SwiftUI

private struct UnitKey: EnvironmentKey { static let defaultValue: CGFloat = 1 }
extension EnvironmentValues {
    /// 1.0 at 1080 points of screen height; every size in the UI is multiplied by this.
    var u: CGFloat {
        get { self[UnitKey.self] }
        set { self[UnitKey.self] = newValue }
    }
}

struct AppTheme: Identifiable, Hashable {
    let id: String
    let name: String
    let bg: Color
    let card: Color
    let accent: Color

    private static func c(_ r: Double, _ g: Double, _ b: Double) -> Color { Color(red: r / 255, green: g / 255, blue: b / 255) }

    static let all: [AppTheme] = [
        AppTheme(id: "black", name: "Black", bg: Color(white: 0.05), card: Color(white: 0.14), accent: c(92, 148, 255)),
        AppTheme(id: "midnight", name: "Midnight", bg: c(8, 11, 26), card: c(22, 28, 56), accent: c(129, 140, 248)),
        AppTheme(id: "ocean", name: "Ocean", bg: c(4, 20, 26), card: c(12, 44, 54), accent: c(34, 211, 238)),
        AppTheme(id: "forest", name: "Forest", bg: c(7, 18, 11), card: c(18, 40, 26), accent: c(74, 175, 80)),
        AppTheme(id: "sunset", name: "Sunset", bg: c(24, 11, 8), card: c(52, 26, 18), accent: c(255, 138, 61)),
        AppTheme(id: "rose", name: "Rose", bg: c(24, 8, 16), card: c(52, 22, 38), accent: c(244, 114, 182)),
        AppTheme(id: "violet", name: "Violet", bg: c(15, 8, 26), card: c(36, 22, 58), accent: c(168, 85, 247)),
        AppTheme(id: "gold", name: "Gold", bg: c(20, 16, 6), card: c(46, 38, 14), accent: c(250, 204, 21)),
    ]
}

final class ThemeStore: ObservableObject {
    static let shared = ThemeStore()
    @Published var currentId: String { didSet { UserDefaults.standard.set(currentId, forKey: "themeId") } }
    init() { currentId = UserDefaults.standard.string(forKey: "themeId") ?? "black" }
    var current: AppTheme { AppTheme.all.first { $0.id == currentId } ?? AppTheme.all[0] }
}

enum Theme {
    static var accent: Color { ThemeStore.shared.current.accent }
    static var bg: Color { ThemeStore.shared.current.bg }
    static var card: Color { ThemeStore.shared.current.card }
    static let green = Color(red: 0.30, green: 0.69, blue: 0.31)
    static let red = Color(red: 0.90, green: 0.29, blue: 0.25)
    static let blue = Color(red: 0.25, green: 0.55, blue: 0.95)
    static let yellow = Color(red: 0.96, green: 0.76, blue: 0.10)
}

/// An Xbox-style button badge followed by what it does.
struct Hint: View {
    let key: String
    let color: Color?
    let text: String
    @Environment(\.u) private var u

    var body: some View {
        HStack(spacing: 10 * u) {
            Text(key)
                .font(.system(size: 22 * u, weight: .heavy))
                .foregroundColor(.white)
                .padding(.horizontal, 10 * u)
                .frame(minWidth: 40 * u, minHeight: 40 * u)
                .background(Capsule().fill(color ?? Color.white.opacity(0.25)))
            Text(text)
                .font(.system(size: 24 * u, weight: .medium))
                .foregroundColor(.white.opacity(0.9))
        }
    }
}

func formatTime(_ seconds: Double) -> String {
    guard seconds.isFinite, seconds >= 0 else { return "0:00" }
    let total = Int(seconds)
    let h = total / 3600, m = (total % 3600) / 60, s = total % 60
    return h > 0 ? String(format: "%d:%02d:%02d", h, m, s) : String(format: "%d:%02d", m, s)
}

struct RemoteImage: View {
    let url: URL?
    @ObservedObject private var art = ArtStore.shared
    var body: some View {
        AsyncImage(url: art.resolve(url)) { phase in
            if let image = phase.image {
                image.resizable().scaledToFill()
            } else {
                Color(white: 0.12)
            }
        }
    }
}

/// A row of button hints shown at the bottom of a screen.
struct HintBar: View {
    let items: [(String, Color?, String)]
    @Environment(\.u) private var u

    var body: some View {
        HStack(spacing: 36 * u) {
            ForEach(Array(items.enumerated()), id: \.offset) { _, item in
                Hint(key: item.0, color: item.1, text: item.2)
            }
        }
    }
}

/// Controller confirmation shown before reloading all catalogs.
struct ReloadConfirmDialog: View {
    @Environment(\.u) private var u
    var body: some View {
        ZStack {
            Color.black.opacity(0.65).ignoresSafeArea()
            VStack(spacing: 24 * u) {
                Text("Reload all catalogs?")
                    .font(.system(size: 44 * u, weight: .bold)).foregroundColor(.white)
                Text("Every row is fetched again. Your position on Home is reset.")
                    .font(.system(size: 28 * u)).foregroundColor(.white.opacity(0.75))
                HintBar(items: [("A", Theme.green, "Reload"), ("B", Theme.red, "Cancel")])
            }
            .padding(50 * u)
            .background(RoundedRectangle(cornerRadius: 28 * u).fill(Theme.card))
        }
    }
}
