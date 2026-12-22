import SwiftUI

/// On-screen keyboard driven entirely by the gamepad.
final class KeyboardModel: ObservableObject {
    enum Mode { case lower, upper, symbols }
    enum Result { case none, done, cancel }

    @Published var text: String
    @Published var mode: Mode = .lower
    @Published var row = 1
    @Published var col = 0
    let title: String
    let secure: Bool

    static let bottom = ["SHIFT", "SYM", "SPACE", "PASTE", "BACK", "CLEAR", "DONE"]

    init(title: String, text: String, secure: Bool) {
        self.title = title
        self.text = text
        self.secure = secure
    }

    var rows: [[String]] {
        let base: [String]
        switch mode {
        case .lower: base = ["1234567890", "qwertyuiop", "asdfghjkl-", "zxcvbnm._@"]
        case .upper: base = ["1234567890", "QWERTYUIOP", "ASDFGHJKL-", "ZXCVBNM._@"]
        case .symbols: base = ["1234567890", "!@#$%^&*()", "-_=+[]{}:;", "'\"/\\|?,.<>~`"]
        }
        return base.map { $0.map { String($0) } } + [Self.bottom]
    }

    func label(_ key: String) -> String {
        switch key {
        case "SHIFT": return mode == .upper ? "abc" : "ABC"
        case "SYM": return mode == .symbols ? "abc" : "#+="
        case "SPACE": return "space"
        case "PASTE": return "paste"
        case "BACK": return "⌫"
        case "CLEAR": return "clear"
        case "DONE": return "Done"
        default: return key
        }
    }

    func press(_ key: String) -> Result {
        switch key {
        case "SHIFT": mode = mode == .upper ? .lower : .upper
        case "SYM": mode = mode == .symbols ? .lower : .symbols
        case "SPACE": text += " "
        case "PASTE": text += UIPasteboard.general.string ?? ""
        case "BACK": if !text.isEmpty { text.removeLast() }
        case "CLEAR": text = ""
        case "DONE": return .done
        default: text += key
        }
        return .none
    }

    func handle(_ action: PadAction) -> Result {
        let all = rows
        switch action {
        case .up: row = max(row - 1, 0)
        case .down: row = min(row + 1, all.count - 1)
        case .left: col = max(col - 1, 0)
        case .right: col = min(col + 1, all[row].count - 1)
        case .a:
            let line = all[row]
            return press(line[min(col, line.count - 1)])
        case .b: return .cancel
        case .x: return press("BACK")
        case .y: return press("SPACE")
        case .lt, .lb: return press("SHIFT")
        case .menu: return .done
        default: break
        }
        col = min(col, max(rows[row].count - 1, 0))
        return .none
    }
}

struct KeyboardView: View {
    @ObservedObject var model: KeyboardModel
    @Environment(\.u) private var u

    var body: some View {
        VStack(spacing: 18 * u) {
            VStack(alignment: .leading, spacing: 6 * u) {
                Text(model.title)
                    .font(.system(size: 24 * u, weight: .medium))
                    .foregroundColor(.white.opacity(0.7))
                Text((model.secure ? String(repeating: "•", count: model.text.count) : model.text) + "▏")
                    .font(.system(size: 38 * u, weight: .semibold, design: .monospaced))
                    .foregroundColor(.white)
                    .lineLimit(1)
                    .truncationMode(.head)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.horizontal, 28 * u)
            .padding(.vertical, 18 * u)
            .background(RoundedRectangle(cornerRadius: 16 * u).fill(Color.white.opacity(0.1)))

            VStack(spacing: 10 * u) {
                ForEach(Array(model.rows.enumerated()), id: \.offset) { r, line in
                    HStack(spacing: 10 * u) {
                        ForEach(Array(line.enumerated()), id: \.offset) { c, key in
                            keyView(key, selected: r == model.row && c == min(model.col, line.count - 1))
                        }
                    }
                }
            }

            HStack(spacing: 30 * u) {
                Hint(key: "A", color: Theme.green, text: "Type")
                Hint(key: "X", color: Theme.blue, text: "Delete")
                Hint(key: "Y", color: Theme.yellow, text: "Space")
                Hint(key: "LT", color: nil, text: "Shift")
                Hint(key: "B", color: Theme.red, text: "Cancel")
                Hint(key: "☰", color: nil, text: "Done")
            }
        }
        .padding(34 * u)
        .background(RoundedRectangle(cornerRadius: 30 * u).fill(Color.black.opacity(0.96)))
        .overlay(RoundedRectangle(cornerRadius: 30 * u).stroke(Color.white.opacity(0.25), lineWidth: 2 * u))
        .frame(maxWidth: 1250 * u)
    }

    private func keyView(_ key: String, selected: Bool) -> some View {
        let special = KeyboardModel.bottom.contains(key)
        let width: CGFloat = key == "SPACE" ? 260 : (special ? 130 : 84)
        return Text(model.label(key))
            .font(.system(size: (special ? 26 : 34) * u, weight: .semibold))
            .foregroundColor(selected ? .black : .white)
            .frame(width: width * u, height: 84 * u)
            .background(RoundedRectangle(cornerRadius: 14 * u).fill(selected ? Color.white : Color.white.opacity(special ? 0.2 : 0.1)))
            .scaleEffect(selected ? 1.08 : 1)
    }
}
