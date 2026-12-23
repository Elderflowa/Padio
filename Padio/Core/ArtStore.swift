import UIKit

/// Custom poster / backdrop images picked from Photos. Overrides are keyed by the original image URL,
/// so every place that shows that image (home, hero, details, streams) picks the custom one up.
final class ArtStore: ObservableObject {
    static let shared = ArtStore()
    @Published private(set) var overrides: [String: String]   // original URL -> file name

    private let directory: URL = {
        let dir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("art", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }()

    init() {
        overrides = (UserDefaults.standard.dictionary(forKey: "artOverrides") as? [String: String]) ?? [:]
    }

    private func save() { UserDefaults.standard.set(overrides, forKey: "artOverrides") }

    func resolve(_ url: URL?) -> URL? {
        guard let url else { return nil }
        if let file = overrides[url.absoluteString] { return directory.appendingPathComponent(file) }
        return url
    }

    func has(_ url: URL?) -> Bool { url.map { overrides[$0.absoluteString] != nil } ?? false }

    /// Stores the picked image (downscaled) as the replacement for `url`.
    func set(_ data: Data, for url: URL) -> Bool {
        guard let image = UIImage(data: data) else { return false }
        let maxSide: CGFloat = 2000
        let scale = min(1, maxSide / max(image.size.width, image.size.height))
        let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1
        let resized = UIGraphicsImageRenderer(size: size, format: format).image { _ in image.draw(in: CGRect(origin: .zero, size: size)) }
        guard let jpeg = resized.jpegData(compressionQuality: 0.9) else { return false }
        let name = UUID().uuidString + ".jpg"
        do { try jpeg.write(to: directory.appendingPathComponent(name)) } catch { return false }
        if let old = overrides[url.absoluteString] { try? FileManager.default.removeItem(at: directory.appendingPathComponent(old)) }
        overrides[url.absoluteString] = name
        save()
        return true
    }

    func clear(_ url: URL?) {
        guard let url, let old = overrides[url.absoluteString] else { return }
        try? FileManager.default.removeItem(at: directory.appendingPathComponent(old))
        overrides.removeValue(forKey: url.absoluteString)
        save()
    }
}
