import SwiftUI

/// Readable summary parsed out of an addon's stream name / description.
struct StreamInfo {
    var addon: String
    var resolution: String?
    var tags: [String] = []
    var languages: [String] = []
    var size: String?
    var seeders: String?
    var fileName: String

    init(_ stream: StreamOption) {
        let parts = stream.title.components(separatedBy: " · ")
        addon = parts.first ?? ""
        let text = stream.title + "\n" + stream.detail
        let lower = text.lowercased()

        if lower.contains("2160") || lower.range(of: #"\b4k\b"#, options: .regularExpression) != nil || lower.contains("uhd") { resolution = "4K" }
        else if lower.contains("1080") { resolution = "1080p" }
        else if lower.contains("720") { resolution = "720p" }
        else if lower.contains("480") || lower.contains("576") { resolution = "SD" }

        let candidates: [(String, [String])] = [
            ("REMUX", ["remux"]), ("BluRay", ["bluray", "blu-ray", "bdrip", "brrip"]), ("WEB-DL", ["web-dl", "webdl", "webrip", "web "]),
            ("HDTV", ["hdtv"]), ("DV", ["dolby vision", "dovi", ".dv.", " dv "]), ("HDR", ["hdr"]),
            ("HEVC", ["hevc", "x265", "h265", "h.265"]), ("AV1", ["av1"]), ("H.264", ["x264", "h264", "h.264", "avc"]),
            ("Atmos", ["atmos"]), ("DTS", ["dts"]), ("10-bit", ["10bit", "10-bit"]),
        ]
        for (label, needles) in candidates where needles.contains(where: { lower.contains($0) }) { tags.append(label) }

        // Flag emojis -> language codes, plus a few common words.
        var langs: [String] = []
        let scalars = Array(text.unicodeScalars)
        var i = 0
        while i + 1 < scalars.count {
            let a = scalars[i].value, b = scalars[i + 1].value
            if (0x1F1E6...0x1F1FF).contains(a), (0x1F1E6...0x1F1FF).contains(b) {
                let code = String(UnicodeScalar(a - 0x1F1E6 + 65)!) + String(UnicodeScalar(b - 0x1F1E6 + 65)!)
                let flag = String(String.UnicodeScalarView([scalars[i], scalars[i + 1]]))
                langs.append("\(flag) \(code == "GB" || code == "US" ? "EN" : code)")
                i += 2
            } else { i += 1 }
        }
        if langs.isEmpty {
            if lower.contains("multi") { langs.append("🌐 Multi") }
            if lower.contains("dual") { langs.append("Dual audio") }
            if lower.contains("english") || lower.range(of: #"\beng\b"#, options: .regularExpression) != nil { langs.append("EN") }
        }
        var seen = Set<String>()
        languages = langs.filter { seen.insert($0).inserted }

        if let range = text.range(of: #"\d+(\.\d+)?\s?(GB|MB)"#, options: [.regularExpression, .caseInsensitive]) { size = String(text[range]) }
        if let range = text.range(of: #"👤\s?\d+"#, options: .regularExpression) {
            seeders = text[range].replacingOccurrences(of: "👤", with: "").trimmingCharacters(in: .whitespaces)
        }
        fileName = stream.detail.components(separatedBy: "\n").first ?? ""
    }
}

/// One stream row's contents. `k` scales sizes (the monitor passes its `u`, the phone a smaller factor).
struct StreamRowBody: View {
    let stream: StreamOption
    let k: CGFloat

    var body: some View {
        let info = StreamInfo(stream)
        HStack(alignment: .top, spacing: 18 * k) {
            Text(info.resolution ?? "—")
                .font(.system(size: 26 * k, weight: .heavy))
                .foregroundColor(.black)
                .frame(width: 96 * k, height: 48 * k)
                .background(RoundedRectangle(cornerRadius: 10 * k).fill(color(info.resolution)))
            VStack(alignment: .leading, spacing: 6 * k) {
                Text(info.tags.isEmpty ? info.addon : info.tags.joined(separator: " · "))
                    .font(.system(size: 28 * k, weight: .bold)).foregroundColor(.white).lineLimit(1)
                HStack(spacing: 12 * k) {
                    ForEach(info.languages.prefix(6), id: \.self) { lang in
                        Text(lang).font(.system(size: 22 * k, weight: .semibold)).foregroundColor(.white)
                            .padding(.horizontal, 10 * k).padding(.vertical, 3 * k)
                            .background(Capsule().fill(Color.white.opacity(0.16)))
                    }
                    if info.languages.isEmpty {
                        Text("Language not listed").font(.system(size: 22 * k)).foregroundColor(.white.opacity(0.45))
                    }
                    if let size = info.size { Label(size, systemImage: "externaldrive").font(.system(size: 22 * k)).foregroundColor(.white.opacity(0.8)) }
                    if let seeders = info.seeders { Label(seeders, systemImage: "person.2").font(.system(size: 22 * k)).foregroundColor(.white.opacity(0.8)) }
                }
                .labelStyle(.titleAndIcon)
                Text(info.fileName.isEmpty ? info.addon : "\(info.addon) · \(info.fileName)")
                    .font(.system(size: 19 * k)).foregroundColor(.white.opacity(0.5)).lineLimit(1)
            }
            Spacer(minLength: 0)
        }
    }

    private func color(_ resolution: String?) -> Color {
        switch resolution {
        case "4K": return Color(red: 1.0, green: 0.78, blue: 0.25)
        case "1080p": return Color(red: 0.55, green: 0.85, blue: 0.55)
        case "720p": return Color(red: 0.6, green: 0.8, blue: 1.0)
        default: return Color.white.opacity(0.7)
        }
    }
}
