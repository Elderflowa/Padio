import Foundation
import GoogleCast

/// Chromecast sender: device discovery, a session, loading media and basic remote control.
final class CastManager: NSObject, ObservableObject, GCKSessionManagerListener, GCKDiscoveryManagerListener, GCKRemoteMediaClientListener {
    static let shared = CastManager()

    @Published var devices: [GCKDevice] = []
    @Published var connectedName: String?
    @Published var title = ""
    @Published var isPaused = false
    @Published var position: Double = 0
    @Published var duration: Double = 0
    @Published var message = ""
    @Published var subtitleTracks: [(id: Int, name: String)] = []
    @Published var activeSubtitle: Int?

    var isConnected: Bool { connectedName != nil }
    private var ready = false
    private var timer: Timer?

    func start() {
        guard !ready else { return }
        let options = GCKCastOptions(discoveryCriteria: GCKDiscoveryCriteria(applicationID: kGCKDefaultMediaReceiverApplicationID))
        options.physicalVolumeButtonsWillControlDeviceVolume = true
        GCKCastContext.setSharedInstanceWith(options)
        let context = GCKCastContext.sharedInstance()
        context.sessionManager.add(self)
        context.discoveryManager.add(self)
        context.discoveryManager.passiveScan = false
        context.discoveryManager.startDiscovery()
        ready = true
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in self?.refresh() }
    }

    private var client: GCKRemoteMediaClient? { GCKCastContext.sharedInstance().sessionManager.currentCastSession?.remoteMediaClient }

    // MARK: Discovery / session

    func didUpdateDeviceList() {
        let manager = GCKCastContext.sharedInstance().discoveryManager
        devices = (0..<manager.deviceCount).map { manager.device(at: $0) }
    }

    func connect(_ device: GCKDevice) {
        message = "Connecting to \(device.friendlyName ?? "device")…"
        GCKCastContext.sharedInstance().sessionManager.startSession(with: device)
    }

    func disconnect() {
        GCKCastContext.sharedInstance().sessionManager.endSessionAndStopCasting(true)
    }

    func sessionManager(_ sessionManager: GCKSessionManager, didStart session: GCKCastSession) { attach(session) }
    func sessionManager(_ sessionManager: GCKSessionManager, didResumeCastSession session: GCKCastSession) { attach(session) }
    func sessionManager(_ sessionManager: GCKSessionManager, didEnd session: GCKCastSession, withError error: Error?) {
        connectedName = nil
        title = ""
        message = error.map { "Disconnected: \($0.localizedDescription)" } ?? ""
    }
    func sessionManager(_ sessionManager: GCKSessionManager, didFailToStart session: GCKCastSession, withError error: Error) {
        message = "Couldn't connect: \(error.localizedDescription)"
    }

    private func attach(_ session: GCKCastSession) {
        connectedName = session.device.friendlyName ?? "Chromecast"
        message = ""
        session.remoteMediaClient?.add(self)
    }

    // MARK: Playback

    func load(_ request: PlayRequest) {
        Task { await loadWithSubtitles(request) }
    }

    func setSubtitle(_ id: Int?) {
        client?.setActiveTrackIDs(id.map { [NSNumber(value: $0)] } ?? [])
        activeSubtitle = id
    }

    /// Picks the preferred language (and English) from the available subtitles and hosts them as WebVTT.
    private func castTracks(for request: PlayRequest) async -> [(GCKMediaTrack, String)] {
        let preferred = Settings.shared.subtitleLang
        guard preferred != "off" else { return [] }
        var options: [SubtitleOption] = []
        if let id = request.jellyfinItemId { options = await JellyfinClient.subtitleOptions(itemId: id) }
        else if let type = request.subType, let videoId = request.subVideoId { options = await AddonClient.subtitles(type: type, videoId: videoId) }
        var languages = [preferred]
        if !Subtitles.matches(preferred, "eng") { languages.append("eng") }
        var result: [(GCKMediaTrack, String)] = []
        for language in languages {
            for option in options.filter({ Subtitles.matches($0.lang, language) }).prefix(2) {
                var hosted = option.url
                if !option.url.path.hasSuffix(".vtt") && !option.url.absoluteString.contains(".vtt") {
                    guard let (data, _) = try? await URLSession.shared.data(from: option.url),
                          let vtt = Subtitles.vtt(fromSRT: data),
                          let local = await LocalSubtitleServer.shared.host(vtt) else { continue }
                    hosted = local
                }
                let id = result.count + 1
                let name = "\(option.langName) · \(option.label)"
                guard let track = GCKMediaTrack(identifier: id, contentIdentifier: hosted.absoluteString, contentType: "text/vtt",
                                          type: .text, textSubtype: .subtitles, name: name,
                                          languageCode: Subtitles.alpha2(option.lang), customData: nil) else { continue }
                result.append((track, name))
            }
        }
        return result
    }

    private func loadWithSubtitles(_ request: PlayRequest) async {
        guard client != nil else { message = "Not connected"; return }
        message = "Loading on \(connectedName ?? "Chromecast")…"
        let tracks = await castTracks(for: request)
        await MainActor.run { sendLoad(request, tracks: tracks) }
    }

    private func sendLoad(_ request: PlayRequest, tracks: [(GCKMediaTrack, String)]) {
        guard let client else { message = "Not connected"; return }
        var url = request.url
        if let id = request.jellyfinItemId, let hls = JellyfinClient.castURL(itemId: id) { url = hls }
        let builder = GCKMediaInformationBuilder(contentURL: url)
        builder.streamType = .buffered
        let path = url.path.lowercased()
        builder.contentType = path.hasSuffix(".m3u8") ? "application/x-mpegURL" : path.hasSuffix(".mkv") ? "video/x-matroska" : "video/mp4"
        let metadata = GCKMediaMetadata(metadataType: .movie)
        metadata.setString(request.title, forKey: kGCKMetadataKeyTitle)
        builder.metadata = metadata
        if !tracks.isEmpty { builder.mediaTracks = tracks.map { $0.0 } }
        let data = GCKMediaLoadRequestDataBuilder()
        data.mediaInformation = builder.build()
        data.autoplay = true
        subtitleTracks = tracks.map { ($0.0.identifier, $0.1) }
        activeSubtitle = tracks.first?.0.identifier
        if let first = tracks.first { data.activeTrackIDs = [NSNumber(value: first.0.identifier)] }
        if let start = request.startAt, start > 0 { data.startTime = start }
        title = request.title
        client.loadMedia(with: data.build())
    }

    func togglePause() {
        guard let client else { return }
        if client.mediaStatus?.playerState == .paused { client.play() } else { client.pause() }
    }

    func seek(by seconds: Double) {
        guard let client else { return }
        let options = GCKMediaSeekOptions()
        options.interval = seconds
        options.relative = true
        client.seek(with: options)
    }

    func stopMedia() { client?.stop() }

    func remoteMediaClient(_ client: GCKRemoteMediaClient, didUpdate mediaStatus: GCKMediaStatus?) { refresh() }

    private func refresh() {
        guard let client else { return }
        isPaused = client.mediaStatus?.playerState == .paused
        position = client.approximateStreamPosition()
        duration = client.mediaStatus?.mediaInformation?.streamDuration ?? 0
        if client.mediaStatus?.playerState == .playing { message = "" }
        if let error = client.mediaStatus?.idleReason, error == .error { message = "The Chromecast couldn't play this stream" }
    }
}
