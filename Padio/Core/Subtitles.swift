import Foundation
import Network

struct SubtitleOption: Identifiable, Hashable {
    let id: String
    let lang: String      // as given by the addon, usually ISO 639-2 ("eng")
    let label: String
    let url: URL
    var langName: String { Subtitles.languageName(lang) }
}

enum Subtitles {
    /// Languages offered in settings: (ISO 639-2 code, name). "off" disables automatic subtitles.
    static let languages: [(String, String)] = [
        ("off", "Off"), ("eng", "English"), ("dan", "Danish"), ("swe", "Swedish"), ("nor", "Norwegian"),
        ("deu", "German"), ("fra", "French"), ("spa", "Spanish"), ("ita", "Italian"), ("por", "Portuguese"),
        ("nld", "Dutch"), ("pol", "Polish"), ("rus", "Russian"), ("jpn", "Japanese"), ("kor", "Korean"), ("zho", "Chinese"),
    ]

    static func alpha2(_ code: String) -> String {
        let lower = code.lowercased()
        if lower.count == 2 { return lower }
        return Locale.LanguageCode(lower).identifier(.alpha2) ?? String(lower.prefix(2))
    }

    static func languageName(_ code: String) -> String {
        Locale(identifier: "en").localizedString(forLanguageCode: alpha2(code)) ?? code.uppercased()
    }

    static func matches(_ a: String, _ b: String) -> Bool { alpha2(a) == alpha2(b) }

    /// SRT -> WebVTT (Chromecast only reads WebVTT).
    static func vtt(fromSRT data: Data) -> Data? {
        guard var text = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1) else { return nil }
        text = text.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\u{FEFF}", with: "")
        if text.hasPrefix("WEBVTT") { return text.data(using: .utf8) }
        text = text.replacingOccurrences(of: #"(\d{2}:\d{2}:\d{2}),(\d{3})"#, with: "$1.$2", options: .regularExpression)
        return ("WEBVTT\n\n" + text).data(using: .utf8)
    }
}

/// Tiny HTTP server on the phone so the Chromecast can fetch converted subtitle files (with CORS).
final class LocalSubtitleServer {
    static let shared = LocalSubtitleServer()
    private var listener: NWListener?
    private var files: [String: Data] = [:]
    private(set) var port: UInt16 = 0
    private let queue = DispatchQueue(label: "padio.subserver")

    func start() async {
        if listener != nil, port != 0 { return }
        guard let l = try? NWListener(using: .tcp) else { return }
        listener = l
        l.newConnectionHandler = { [weak self] connection in self?.handle(connection) }
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            var resumed = false
            l.stateUpdateHandler = { [weak self] state in
                if case .ready = state, !resumed {
                    resumed = true
                    self?.port = l.port?.rawValue ?? 0
                    continuation.resume()
                } else if case .failed = state, !resumed {
                    resumed = true
                    continuation.resume()
                }
            }
            l.start(queue: queue)
        }
    }

    /// Returns the URL the Chromecast should use for these bytes.
    func host(_ data: Data) async -> URL? {
        await start()
        guard port != 0, let ip = Self.localIP() else { return nil }
        let name = UUID().uuidString + ".vtt"
        queue.sync { files[name] = data }
        return URL(string: "http://\(ip):\(port)/\(name)")
    }

    private func handle(_ connection: NWConnection) {
        connection.start(queue: queue)
        connection.receive(minimumIncompleteLength: 1, maximumLength: 8192) { [weak self] data, _, _, _ in
            guard let self, let data, let request = String(data: data, encoding: .utf8) else { connection.cancel(); return }
            let path = request.components(separatedBy: " ").dropFirst().first?.trimmingCharacters(in: CharacterSet(charactersIn: "/")) ?? ""
            let body = self.files[path]
            var head = "HTTP/1.1 \(body == nil ? "404 Not Found" : "200 OK")\r\nAccess-Control-Allow-Origin: *\r\nContent-Type: text/vtt; charset=utf-8\r\nConnection: close\r\n"
            head += "Content-Length: \(body?.count ?? 0)\r\n\r\n"
            var out = Data(head.utf8)
            if let body, request.hasPrefix("GET") { out.append(body) }
            connection.send(content: out, completion: .contentProcessed { _ in connection.cancel() })
        }
    }

    static func localIP() -> String? {
        var address: String?
        var ifaddr: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifaddr) == 0, let first = ifaddr else { return nil }
        defer { freeifaddrs(ifaddr) }
        for pointer in sequence(first: first, next: { $0.pointee.ifa_next }) {
            let interface = pointer.pointee
            guard interface.ifa_addr.pointee.sa_family == UInt8(AF_INET), String(cString: interface.ifa_name) == "en0" else { continue }
            var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            getnameinfo(interface.ifa_addr, socklen_t(interface.ifa_addr.pointee.sa_len), &host, socklen_t(host.count), nil, 0, NI_NUMERICHOST)
            address = String(cString: host)
        }
        return address
    }
}
