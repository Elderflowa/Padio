import Foundation

/// Remembers where each title was stopped, so playback can resume.
enum ProgressStore {
    private static let storeKey = "playbackProgress"

    private static var all: [String: [Double]] {
        UserDefaults.standard.dictionary(forKey: storeKey) as? [String: [Double]] ?? [:]
    }

    static func save(_ key: String, position: Double, duration: Double) {
        guard !key.isEmpty, duration > 0 else { return }
        var dictionary = all
        if position > duration - 60 {
            dictionary[key] = nil
        } else if position > 20 {
            dictionary[key] = [position, duration]
        }
        UserDefaults.standard.set(dictionary, forKey: storeKey)
    }

    static func resume(_ key: String) -> Double? {
        guard !key.isEmpty, let entry = all[key], let position = entry.first, position > 20 else { return nil }
        return position
    }
}
