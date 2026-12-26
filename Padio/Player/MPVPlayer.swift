import UIKit
import QuartzCore
import Libmpv

/// Thin libmpv wrapper. The video renders into `metalLayer`, which the active window's
/// PlayerHostView attaches (phone or external monitor).
final class MPVPlayer: ObservableObject {
    static let shared = MPVPlayer()

    let metalLayer = CAMetalLayer()
    private var mpv: OpaquePointer?
    private let eventQueue = DispatchQueue(label: "padio.mpv.events", qos: .userInitiated)
    private var timer: Timer?
    private var lastDrawableSize = CGSize.zero

    @Published var isLoading = false
    @Published var isPaused = false
    @Published var position: Double = 0
    @Published var duration: Double = 0
    @Published var errorText: String?

    init() {
        metalLayer.contentsGravity = .resize
        metalLayer.framebufferOnly = true
        metalLayer.backgroundColor = UIColor.black.cgColor
        metalLayer.wantsExtendedDynamicRangeContent = true
        metalLayer.anchorPoint = .zero
        metalLayer.position = .zero
    }

    // MARK: - Surface

    func layout(size: CGSize, scale: CGFloat) {
        guard size.width > 1, size.height > 1 else { return }
        let drawable = CGSize(width: (size.width * scale).rounded(), height: (size.height * scale).rounded())
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        metalLayer.contentsScale = scale
        metalLayer.position = .zero
        metalLayer.bounds = CGRect(origin: .zero, size: size)
        if drawable != lastDrawableSize {
            // mpv's moltenvk context polls drawableSize and resizes its swapchain.
            metalLayer.drawableSize = drawable
            lastDrawableSize = drawable
        }
        CATransaction.commit()
    }

    // MARK: - Lifecycle

    func play(_ url: URL, start: Double? = nil) {
        stop()
        errorText = nil
        isLoading = true
        isPaused = false
        position = 0
        duration = 0
        setup()
        if let mpv { mpv_set_property_string(mpv, "start", start.map { String(Int($0)) } ?? "none") }
        command(["loadfile", url.absoluteString, "replace"])
        timer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
            guard let self, self.mpv != nil else { return }
            self.position = max(self.getDouble("time-pos"), 0)
            self.duration = max(self.getDouble("duration"), 0)
        }
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        guard let handle = mpv else { return }
        mpv = nil
        mpv_set_wakeup_callback(handle, nil, nil)
        eventQueue.async { mpv_terminate_destroy(handle) }
        isLoading = false
        isPaused = false
    }

    private func setup() {
        guard let handle = mpv_create() else {
            errorText = "Could not start the player"
            return
        }
        mpv = handle
        mpv_request_log_messages(handle, "warn")

        var layerPointer = Int64(Int(bitPattern: Unmanaged.passUnretained(metalLayer).toOpaque()))
        mpv_set_option(handle, "wid", MPV_FORMAT_INT64, &layerPointer)

        let options: [(String, String)] = [
            ("vo", "gpu-next"), ("gpu-api", "vulkan"), ("gpu-context", "moltenvk"),
            ("hwdec", "videotoolbox"), ("hwdec-software-fallback", "300"),
            ("ao", "audiounit"), ("audio-channels", "auto"), ("audio-fallback-to-null", "yes"),
            ("vulkan-swap-mode", "fifo"), ("vulkan-queue-count", "1"),
            ("vulkan-async-compute", "no"), ("vulkan-async-transfer", "no"),
            ("video-rotate", "no"), ("keep-open", "yes"),
            ("target-colorspace-hint", "yes"), ("tone-mapping", "auto"), ("hdr-compute-peak", "yes"),
            ("cache", "yes"), ("demuxer-max-bytes", "200MiB"), ("demuxer-readahead-secs", "60"),
            ("network-timeout", "30"),
            ("alang", "eng,en,jpn,ja"), ("slang", "eng,en"),
            ("subs-match-os-language", "yes"), ("subs-fallback", "yes"), ("sub-ass-override", "no"),
        ]
        for (name, value) in options { mpv_set_option_string(handle, name, value) }

        if let font = Bundle.main.url(forResource: "NotoSans-Regular", withExtension: "ttf") {
            let directory = font.deletingLastPathComponent().path
            mpv_set_option_string(handle, "config", "yes")
            mpv_set_option_string(handle, "config-dir", directory)
            mpv_set_option_string(handle, "sub-fonts-dir", directory)
            mpv_set_option_string(handle, "sub-font", "Noto Sans")
        }

        mpv_initialize(handle)

        for name in ["pause", "paused-for-cache", "core-idle", "eof-reached", "seeking"] {
            mpv_observe_property(handle, 0, name, MPV_FORMAT_FLAG)
        }
        mpv_set_wakeup_callback(handle, { context in
            guard let context else { return }
            Unmanaged<MPVPlayer>.fromOpaque(context).takeUnretainedValue().readEvents()
        }, Unmanaged.passUnretained(self).toOpaque())
    }

    // MARK: - Events

    private func readEvents() {
        eventQueue.async { [weak self] in
            guard let self else { return }
            while let handle = self.mpv {
                guard let event = mpv_wait_event(handle, 0) else { break }
                let id = event.pointee.event_id
                if id == MPV_EVENT_NONE { break }
                switch id {
                case MPV_EVENT_PROPERTY_CHANGE, MPV_EVENT_FILE_LOADED, MPV_EVENT_PLAYBACK_RESTART:
                    DispatchQueue.main.async { self.refreshState() }
                case MPV_EVENT_END_FILE:
                    if let data = event.pointee.data {
                        let end = UnsafePointer<mpv_event_end_file>(OpaquePointer(data)).pointee
                        if end.reason == MPV_END_FILE_REASON_ERROR {
                            let text = String(cString: mpv_error_string(end.error))
                            DispatchQueue.main.async { self.errorText = "Playback error: \(text)" }
                        }
                    }
                case MPV_EVENT_SHUTDOWN:
                    return
                default:
                    break
                }
            }
        }
    }

    private func refreshState() {
        guard mpv != nil else { return }
        let paused = getFlag("pause")
        let idle = getFlag("core-idle")
        let eof = getFlag("eof-reached")
        let seeking = getFlag("seeking")
        let buffering = getFlag("paused-for-cache")
        isPaused = paused
        isLoading = (idle && !paused && !eof) || seeking || buffering
    }

    // MARK: - Controls

    func togglePause() { command(["cycle", "pause"]) }

    func seek(by seconds: Double) { command(["seek", String(seconds), "relative"]) }

    /// Returns the new volume (0...130).
    func changeVolume(by delta: Double) -> Int {
        let value = min(max(getDouble("volume") + delta, 0), 130)
        if let mpv { mpv_set_property_string(mpv, "volume", String(value)) }
        return Int(value.rounded())
    }

    func cycleAudio() -> String {
        command(["cycle", "aid"])
        return trackLabel(kind: "audio", property: "aid", name: "Audio")
    }

    struct SubTrack: Identifiable {
        let id: Int
        let title: String
        let selected: Bool
    }

    /// Subtitle tracks currently known to mpv (embedded and added).
    func subtitleTracks() -> [SubTrack] {
        guard let json = getString("track-list"), let data = json.data(using: .utf8),
              let list = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] else { return [] }
        return list.compactMap { track in
            guard track["type"] as? String == "sub", let id = track["id"] as? Int else { return nil }
            let lang = (track["lang"] as? String).map { Subtitles.languageName($0) } ?? "Unknown"
            let title = track["title"] as? String
            let external = track["external"] as? Bool == true
            let label = [lang, title, external ? nil : "embedded"].compactMap { $0 }.joined(separator: " · ")
            return SubTrack(id: id, title: label, selected: track["selected"] as? Bool == true)
        }
    }

    func selectSubtitle(_ id: Int?) {
        guard let mpv else { return }
        mpv_set_property_string(mpv, "sid", id.map(String.init) ?? "no")
    }

    /// Adds an external subtitle file. Selecting it makes it the active one.
    func addSubtitle(_ url: URL, title: String, lang: String, select: Bool) {
        command(["sub-add", url.absoluteString, select ? "select" : "auto", title, Subtitles.alpha2(lang)])
    }

    func cycleSubtitles() -> String {
        command(["cycle", "sid"])
        return trackLabel(kind: "sub", property: "sid", name: "Subtitles")
    }

    private func trackLabel(kind: String, property: String, name: String) -> String {
        let current = getString(property) ?? "no"
        if current == "no" || current == "false" { return "\(name): off" }
        let parts = [getString("current-tracks/\(kind)/lang"), getString("current-tracks/\(kind)/title")].compactMap { $0 }
        return "\(name): " + (parts.isEmpty ? "track \(current)" : parts.joined(separator: " – "))
    }

    // MARK: - Helpers

    private func command(_ args: [String]) {
        guard let mpv else { return }
        var cargs: [UnsafePointer<CChar>?] = args.map { UnsafePointer(strdup($0)) }
        cargs.append(nil)
        mpv_command(mpv, &cargs)
        for pointer in cargs { if let pointer { free(UnsafeMutablePointer(mutating: pointer)) } }
    }

    private func getDouble(_ name: String) -> Double {
        guard let mpv else { return 0 }
        var data = Double()
        mpv_get_property(mpv, name, MPV_FORMAT_DOUBLE, &data)
        return data
    }

    private func getFlag(_ name: String) -> Bool {
        guard let mpv else { return false }
        var data = Int64()
        mpv_get_property(mpv, name, MPV_FORMAT_FLAG, &data)
        return data > 0
    }

    private func getString(_ name: String) -> String? {
        guard let mpv, let cString = mpv_get_property_string(mpv, name) else { return nil }
        defer { mpv_free(cString) }
        return String(cString: cString)
    }
}
