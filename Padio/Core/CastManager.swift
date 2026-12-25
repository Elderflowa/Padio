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
        let data = GCKMediaLoadRequestDataBuilder()
        data.mediaInformation = builder.build()
        data.autoplay = true
        if let start = request.startAt, start > 0 { data.startTime = start }
        title = request.title
        message = "Loading on \(connectedName ?? "Chromecast")…"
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
