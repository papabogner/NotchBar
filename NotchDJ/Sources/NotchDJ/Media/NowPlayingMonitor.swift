import AppKit
import Combine

/// Music and Spotify only, and only when one of them posts a playback change.
/// Nothing polls, so a quiet Mac stays idle. Artwork is fetched once per track.
@MainActor
final class NowPlayingMonitor: ObservableObject {
    @Published private(set) var entry: NowPlaying?
    @Published private(set) var artwork: NSImage?
    /// Keep each player separately: a deck must never borrow the other app's track or cover.
    @Published private(set) var entries: [String: NowPlaying] = [:]
    @Published private(set) var artworks: [String: NSImage] = [:]

    /// Players that can't be scripted get the system media keys when this returns true.
    var mediaKeysAllowed: @MainActor () -> Bool = { false }

    private var artworkKeys: [String: String] = [:]
    private var refreshing = false
    private var refreshAgain = false
    private var started = false
    private let isPreview: Bool

    init(preview: NowPlaying? = nil, artwork: NSImage? = nil, additionalPreviews: [NowPlaying] = []) {
        isPreview = preview != nil
        entry = preview
        self.artwork = artwork
        for item in additionalPreviews { entries[item.source.bundleID] = item }
        if let preview {
            entries[preview.source.bundleID] = preview
            artworks[preview.source.bundleID] = artwork
        }
    }

    func entry(for bundleID: String?) -> NowPlaying? {
        bundleID.flatMap { entries[$0] }
    }

    func artwork(for bundleID: String?) -> NSImage? {
        bundleID.flatMap { artworks[$0] }
    }

    func start() {
        guard !isPreview, !started else { return }
        started = true
        let center = DistributedNotificationCenter.default()
        let monitor = self
        for name in ["com.apple.Music.playerInfo", "com.spotify.client.PlaybackStateChanged"] {
            center.addObserver(forName: Notification.Name(name), object: nil, queue: .main) { _ in
                MainActor.assumeIsolated { monitor.refresh() }
            }
        }
        refresh()
    }

    /// Reads Music and Spotify off the main thread. Calls during a read are folded into one more read.
    func refresh() {
        guard !isPreview else { return }
        if refreshing {
            refreshAgain = true
            return
        }
        refreshing = true
        let musicRunning = MediaSource.music.isRunning
        let spotifyRunning = MediaSource.spotify.isRunning
        let knownKeys = artworkKeys
        let monitor = self
        Task.detached(priority: .userInitiated) {
            let music = musicRunning ? PlayerScripts.nowPlaying(.music) : nil
            let spotify = spotifyRunning ? PlayerScripts.nowPlaying(.spotify) : nil
            let players = [music, spotify].compactMap { $0 }
            var images: [String: Data] = [:]
            for player in players where knownKeys[player.source.bundleID] != player.trackID {
                images[player.source.bundleID] = Self.artworkData(for: player)
            }
            let artworkData = images
            await MainActor.run {
                monitor.apply(players, artworkData: artworkData)
            }
        }
    }

    // MARK: Transport

    func togglePlay() { send(.toggle) }
    func next() { send(.next) }
    func previous() { send(.previous) }

    /// Scriptable players are addressed directly, even when the other deck owns Now Playing.
    /// Other apps receive a PID-scoped media key through the existing Accessibility gate.
    func togglePlay(bundleID: String) {
        if isPreview {
            guard var item = entries[bundleID] else { return }
            item.elapsed = item.elapsed(at: Date())
            item.fetchedAt = Date()
            item.isPlaying.toggle()
            entries[bundleID] = item
            if entry?.source.bundleID == bundleID { entry = item }
            return
        }
        let source = MediaSource.forBundle(bundleID)
        guard source.isRunning else { return }
        if source.isScriptable {
            Task.detached(priority: .userInitiated) { [weak self] in
                PlayerScripts.send(.toggle, to: source)
                await self?.refresh()
            }
        } else if mediaKeysAllowed(), let app = source.runningApp {
            MediaKey.post(.toggle, to: app.processIdentifier)
        }
    }

    func canTogglePlay(bundleID: String?) -> Bool {
        guard let bundleID else { return false }
        if isPreview { return true }
        let source = MediaSource.forBundle(bundleID)
        return source.isRunning && (source.isScriptable || mediaKeysAllowed())
    }

    /// Media keys for whatever macOS treats as the current player, when nothing scriptable is playing.
    func sendMediaKey(_ command: PlayerScripts.Command) {
        guard !isPreview, mediaKeysAllowed() else { return }
        MediaKey.post(command)
    }

    func seek(to seconds: Double) {
        guard var current = entry, current.hasTimeline else { return }
        let target = min(current.duration, max(0, seconds))
        current.elapsed = target
        current.fetchedAt = Date()
        entry = current
        entries[current.source.bundleID] = current
        guard !isPreview, current.source.isScriptable else { return }
        let source = current.source
        Task.detached(priority: .userInitiated) {
            PlayerScripts.seek(source, to: target)
        }
    }

    private func send(_ command: PlayerScripts.Command) {
        if isPreview {
            if command == .toggle, let id = entry?.source.bundleID { togglePlay(bundleID: id) }
            return
        }
        guard let source = entry?.source, source.isScriptable else {
            sendMediaKey(command)
            return
        }
        Task.detached(priority: .userInitiated) {
            PlayerScripts.send(command, to: source)
        }
    }

    private func apply(_ players: [NowPlaying], artworkData: [String: Data]) {
        refreshing = false
        let next = players.first { $0.isPlaying } ?? players.first
        var updated: [String: NowPlaying] = [:]
        var covers: [String: NSImage] = [:]
        var keys: [String: String] = [:]
        for player in players {
            let id = player.source.bundleID
            updated[id] = player.differs(from: entries[id]) ? player : entries[id]
            covers[id] = artworkKeys[id] == player.trackID
                ? artworks[id] : artworkData[id].flatMap { NSImage(data: $0) }
            // A transient fetch/decode failure must not suppress all retries for this track.
            if covers[id] != nil { keys[id] = player.trackID }
        }
        if updated != entries { entries = updated }
        artworkKeys = keys
        artworks = covers
        if let next {
            if next.differs(from: entry) { entry = next }
        } else if entry != nil {
            entry = nil
        }
        artwork = next.flatMap { covers[$0.source.bundleID] }
        if refreshAgain {
            refreshAgain = false
            refresh()
        }
    }

    nonisolated private static func artworkData(for entry: NowPlaying?) -> Data? {
        guard let entry else { return nil }
        switch entry.source.kind {
        case .music:
            return PlayerScripts.musicArtwork()
        case .spotify:
            guard let url = PlayerScripts.spotifyArtworkURL() else { return nil }
            return try? Data(contentsOf: url)
        default:
            return nil
        }
    }
}
