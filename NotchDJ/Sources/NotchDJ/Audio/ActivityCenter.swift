// Based on NotchBar (https://github.com/srisanthosh/NotchBar), GPLv3.
// Original copyright remains with the NotchBar authors. Notch DJ changes are under the same license.
import AppKit
import Combine
import Foundation

/// One live source for the collapsed notch and the HOME "Now on this Mac" list.
struct ActivitySource: Identifiable, Equatable, Sendable {
    enum Kind: String, Sendable {
        case playback, microphone, recent
    }

    var id: String { "\(kind.rawValue):\(bundleID)" }
    var bundleID: String
    var name: String
    var kind: Kind
    var startedAt: Date
}

/// Always-on view of what is making sound, using the mic, or using the camera.
///
/// Built on `AudioActivityMonitor` (no permission) plus CoreMediaIO for the camera flag.
/// Starts at launch so the closed notch can react without opening the panel.
@MainActor
final class ActivityCenter: ObservableObject {
    @Published private(set) var sources: [ActivitySource] = []
    @Published private(set) var primaryBundleID: String?
    @Published private(set) var microphoneOn = false
    @Published private(set) var cameraOn = false
    /// Bundle IDs that began playing since the last peek was considered.
    @Published private(set) var newestBundleID: String?

    private let activity: AudioActivityMonitor
    private let camera = CameraActivityMonitor()
    private let now: NowPlayingMonitor
    private var started = false
    private var playbackToken: UUID?
    private var recordingToken: UUID?
    private var nowPlayingToken: AnyCancellable?
    private var startTimes: [String: Date] = [:]
    private var recent: [String: (name: String, at: Date)] = [:]
    private var knownPlaying: Set<String> = []
    private var peekCooldown: [String: Date] = [:]
    private let isPreview: Bool

    init(activity: AudioActivityMonitor? = nil, now: NowPlayingMonitor, preview: Bool = false) {
        self.activity = activity ?? .shared
        self.now = now
        isPreview = preview
        if preview {
            sources = [
                ActivitySource(bundleID: "com.spotify.client", name: "Spotify", kind: .playback, startedAt: Date()),
            ]
            primaryBundleID = "com.spotify.client"
        }
    }

    func start() {
        guard !isPreview, !started else { return }
        started = true
        activity.start()
        camera.start()
        let center = self
        playbackToken = activity.observePlayback {
            MainActor.assumeIsolated { center.refresh() }
        }
        recordingToken = activity.observeRecording {
            MainActor.assumeIsolated { center.refresh() }
        }
        nowPlayingToken = now.$entry.sink { [weak self] _ in
            // @Published emits before entry is stored; refresh after the new value is available.
            DispatchQueue.main.async { self?.refresh() }
        }
        camera.onChange = { center.refreshCamera() }
        refresh()
        refreshCamera()
    }

    /// Apps making sound right now, newest last.
    var playing: [AudioApp] {
        var apps = activity.playing
        if let entry = now.entry, entry.isPlaying,
           !apps.contains(where: { $0.bundleID == entry.source.bundleID }) {
            apps.append(AudioApp(bundleID: entry.source.bundleID, name: entry.source.appName))
        }
        return apps
    }

    var playingCount: Int { playing.count }

    var hasLiveAudio: Bool { !playing.isEmpty }

    /// Whether a source peek should show for `bundleID` (cooldown and frontmost rules).
    func shouldPeek(for bundleID: String, panelOpen: Bool) -> Bool {
        guard !panelOpen else { return false }
        if let until = peekCooldown[bundleID], until > Date() { return false }
        if NSRunningApplication.runningApplications(withBundleIdentifier: bundleID)
            .contains(where: \.isActive) { return false }
        return true
    }

    func notePeekShown(for bundleID: String) {
        peekCooldown[bundleID] = Date().addingTimeInterval(120)
        newestBundleID = nil
    }

    func consumeNewest() -> String? {
        let value = newestBundleID
        newestBundleID = nil
        return value
    }

    private func refreshCamera() {
        let on = camera.isOn
        if on != cameraOn { cameraOn = on }
    }

    private func refresh() {
        let playing = self.playing
        let recording = activity.recording
        let nowPlaying = Set(playing.map(\.bundleID))
        let added = nowPlaying.subtracting(knownPlaying)
        for app in playing {
            if startTimes[app.bundleID] == nil { startTimes[app.bundleID] = Date() }
            recent[app.bundleID] = (app.name, Date())
        }
        for id in startTimes.keys where !nowPlaying.contains(id) {
            startTimes.removeValue(forKey: id)
        }
        // Drop recents older than two minutes.
        let cutoff = Date().addingTimeInterval(-120)
        recent = recent.filter { nowPlaying.contains($0.key) || $0.value.at > cutoff }

        if let firstNew = added.compactMap({ id in playing.first(where: { $0.bundleID == id }) }).last {
            newestBundleID = firstNew.bundleID
        }
        knownPlaying = nowPlaying

        var next: [ActivitySource] = []
        for app in playing.reversed() {
            next.append(ActivitySource(bundleID: app.bundleID, name: app.name, kind: .playback,
                                       startedAt: startTimes[app.bundleID] ?? Date()))
        }
        for app in recording where !nowPlaying.contains(app.bundleID) {
            next.append(ActivitySource(bundleID: app.bundleID, name: app.name, kind: .microphone,
                                       startedAt: Date()))
        }
        let listed = Set(next.map(\.bundleID))
        let recentRows = recent
            .filter { !listed.contains($0.key) }
            .sorted { $0.value.at > $1.value.at }
            .prefix(4)
        for (id, info) in recentRows {
            next.append(ActivitySource(bundleID: id, name: info.name, kind: .recent, startedAt: info.at))
        }
        if next != sources { sources = next }

        let primary: String?
        if let entry = now.entry, entry.isPlaying {
            primary = entry.source.bundleID
        } else {
            primary = playing.last?.bundleID
        }
        if primary != primaryBundleID { primaryBundleID = primary }

        let mic = !recording.isEmpty
        if mic != microphoneOn { microphoneOn = mic }
    }
}
