import SwiftUI

private struct UnitKey: EnvironmentKey { static let defaultValue: CGFloat = 1 }
extension EnvironmentValues {
    /// 1.0 at 1080 points of screen height; every size in the UI is multiplied by this.
    var u: CGFloat {
        get { self[UnitKey.self] }
        set { self[UnitKey.self] = newValue }
    }
}

enum Theme {
    static let accent = Color(red: 0.36, green: 0.58, blue: 1.0)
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
    var body: some View {
        AsyncImage(url: url) { phase in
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
