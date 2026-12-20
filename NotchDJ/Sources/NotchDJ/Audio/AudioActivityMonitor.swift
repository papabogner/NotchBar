// Based on NotchBar (https://github.com/srisanthosh/NotchBar), GPLv3.
// Original copyright remains with the NotchBar authors. Notch DJ changes are under the same license.
import AppKit
import CoreAudio
import Darwin

/// An app that is currently sending sound to an output device.
struct AudioApp: Equatable, Sendable {
    let bundleID: String
    let name: String
}

/// One playing app and the Core Audio process objects behind it, helpers included.
/// Process taps take these object IDs, not PIDs.
struct PlayingProcessGroup: Equatable, Sendable {
    var app: AudioApp
    var processObjects: [AudioObjectID]
}

/// An app that has a Core Audio process, whether or not it is currently playing.
struct CapableAudioApp: Equatable {
    var app: AudioApp
    var playing: Bool
    /// Process objects that are sending sound right now. Empty while the app is idle.
    var outputObjects: [AudioObjectID]
}

/// Helpers without a regular application bundle still own real Core Audio process objects.
/// Keep one stable mixer identity while retaining those objects for the volume taps.
enum AudioHelperIdentity {
    static let quickLookID = "com.apple.finder.quicklook"
    static let quickLookName = "Quick Look (Finder)"

    static func isQuickLook(bundleID: String?, processName: String?) -> Bool {
        let bundle = bundleID?.lowercased() ?? ""
        let name = processName?.lowercased() ?? ""
        return bundle == "com.apple.quicklook" || bundle.hasPrefix("com.apple.quicklook.")
            || bundle == "com.apple.quicklookuiservice"
            || name == "quicklookuiservice" || name == "quicklooksatellite" || name == "quicklookd"
    }

    /// Alerts are controlled by the pinned Systemtöne strip, never by tapping the sound server.
    static func isSystemSoundServer(bundleID: String?, processName: String?) -> Bool {
        let bundle = bundleID?.lowercased() ?? ""
        let name = processName?.lowercased() ?? ""
        return bundle == "com.apple.audio.systemsoundserver" || bundle == "com.apple.audio.systemsoundserverd"
            || bundle == "com.apple.systemsoundserverd"
            || name == "systemsoundserverd" || name == "systemsoundserver"
    }
}

/// Knows which apps are making sound, and which are using the microphone, from CoreAudio's
/// process list (macOS 14.4+).
///
/// It needs no permission. This is how NotchBar notices playback in apps without a scripting
/// interface, and dictation apps like Handy listening.
///
/// Which notifications fire matters. On current macOS, CoreAudio never announces changes to a
/// process's "running output" or "running input" flags, even though their values change. It
/// does announce a process's general "running" flag, each device starting or stopping, and
/// processes coming and going. NotchBar listens to those and then reads the flags it needs.
/// A process's input flag can lag its microphone by about a second, so after each change NotchBar
/// looks again a little later. Nothing polls.
@MainActor
final class AudioActivityMonitor {
    static let shared = AudioActivityMonitor()

    private(set) var playing: [AudioApp] = []
    /// Apps currently recording from a microphone.
    private(set) var recording: [AudioApp] = []
    var onChange: (() -> Void)?
    var onRecordingChange: (() -> Void)?
    /// Extra listeners for the volume mixer. `onChange` stays a single callback so media
    /// detection is left exactly as it is; this list is empty until the mixer tab is open.
    private var playbackObservers: [UUID: () -> Void] = [:]
    /// Auto-ducking listens here: a call app using the microphone is what counts as a call.
    private var recordingObservers: [UUID: () -> Void] = [:]
    private var lastGroups: [PlayingProcessGroup] = []
    private var lastCapable: [CapableAudioApp] = []
    private var started = false
    private var watchedDevices: Set<AudioObjectID> = []
    private var inputFollowUps: [DispatchWorkItem] = []

    private var watched: Set<AudioObjectID> = []
    private var pendingEvaluation: DispatchWorkItem?
    private let ownPID = ProcessInfo.processInfo.processIdentifier

    private typealias ResponsibleFunction = @convention(c) (pid_t) -> pid_t
    /// Maps a helper process, such as "Google Chrome Helper", to the app it belongs to.
    private let responsiblePID: ResponsibleFunction? = dlsym(dlopen(nil, RTLD_NOW), "responsibility_get_pid_responsible_for_pid")
        .map { unsafeBitCast($0, to: ResponsibleFunction.self) }

    /// Call and chat apps keep their audio open while idle, ready for a ringtone or a call, so
    /// that isn't media. macOS already shows calls with the microphone indicator.
    private static let alwaysOpenApps: Set<String> = [
        "com.microsoft.teams2", "com.microsoft.teams", "com.tinyspeck.slackmacgap", "us.zoom.xos",
        "Cisco-Systems.Spark", "com.cisco.webexmeetingsapp", "com.microsoft.Outlook",
    ]

    /// Apple's own processes make sound for alerts and system UI. Only these count as media.
    private static let mediaApps: Set<String> = ["com.apple.Safari", "com.apple.Music", "com.apple.TV", "com.apple.podcasts",
                                                 "com.apple.QuickTimePlayerX", "com.apple.FaceTime"]

    private static var processListAddress = address(kAudioHardwarePropertyProcessObjectList)
    private static var isRunningOutputAddress = address(kAudioProcessPropertyIsRunningOutput)
    private static var isRunningInputAddress = address(kAudioProcessPropertyIsRunningInput)
    private static var processRunningAddress = address(kAudioProcessPropertyIsRunning)
    private static var deviceListAddress = address(kAudioHardwarePropertyDevices)
    private static var deviceRunningAddress = address(kAudioDevicePropertyDeviceIsRunningSomewhere)

    /// Something started or stopped: a process, a device, or the list of processes.
    private lazy var activityChanged: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
        MainActor.assumeIsolated { self?.scheduleBothEvaluations() }
    }

    func start() {
        guard !started else { return }
        started = true
        let system = AudioObjectID(kAudioObjectSystemObject)
        AudioObjectAddPropertyListenerBlock(system, &Self.processListAddress, .main) { [weak self] _, _ in
            MainActor.assumeIsolated {
                self?.watchNewProcesses()
                self?.scheduleBothEvaluations()
            }
        }
        AudioObjectAddPropertyListenerBlock(system, &Self.deviceListAddress, .main) { [weak self] _, _ in
            MainActor.assumeIsolated { self?.watchNewDevices() }
        }
        watchNewProcesses()
        watchNewDevices()
        evaluate()
        evaluateInput()
    }

    private func watchNewProcesses() {
        let current = Set(processObjects())
        for process in current.subtracting(watched) {
            AudioObjectAddPropertyListenerBlock(process, &Self.processRunningAddress, .main, activityChanged)
        }
        // Listeners on processes that exited go away with their objects.
        watched = current
    }

    /// Listens for each speaker and microphone starting or stopping, including ones plugged in later.
    private func watchNewDevices() {
        let current = Set(devices())
        for device in current.subtracting(watchedDevices) {
            AudioObjectAddPropertyListenerBlock(device, &Self.deviceRunningAddress, .main, activityChanged)
        }
        watchedDevices = current
    }

    private func scheduleBothEvaluations() {
        scheduleEvaluation()
        scheduleInputEvaluation()
    }

    /// Sound has to last a moment before it counts, which ignores alert blips, and the same
    /// delay lets the short gap between two tracks pass without a flicker.
    private func scheduleEvaluation() {
        pendingEvaluation?.cancel()
        let work = DispatchWorkItem { [weak self] in MainActor.assumeIsolated { self?.evaluate() } }
        pendingEvaluation = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8, execute: work)
    }

    /// Recording should show the moment you press the dictation key, so the first look is quick.
    /// The follow-ups catch a recording flag that changes after the notification.
    private func scheduleInputEvaluation() {
        inputFollowUps.forEach { $0.cancel() }
        inputFollowUps = [0.15, 1.2, 2.5].map { delay in
            let work = DispatchWorkItem { [weak self] in MainActor.assumeIsolated { self?.evaluateInput() } }
            DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
            return work
        }
    }

    private func evaluateInput() {
        var apps: [AudioApp] = []
        for process in watched where isRunning(process, &Self.isRunningInputAddress) {
            guard let app = owningApp(of: process, includeMenuBarApps: true), !apps.contains(app) else { continue }
            apps.append(app)
        }
        guard apps != recording else { return }
        recording = apps
        onRecordingChange?()
        let observers = recordingObservers
        observers.values.forEach { $0() }
    }

    private func evaluate() {
        var apps: [AudioApp] = []
        for process in watched where isRunning(process, &Self.isRunningOutputAddress) {
            guard let app = owningApp(of: process), !apps.contains(app), !Self.alwaysOpenApps.contains(app.bundleID) else { continue }
            apps.append(app)
        }
        // Keep the order things started in, so the newest player is last.
        let ordered = playing.filter(apps.contains) + apps.filter { !playing.contains($0) }
        if ordered != playing {
            playing = ordered
            onChange?()
        }
        // The mixer also needs to know when a helper starts or stops inside an app that was
        // already playing. That doesn't change `playing`, so media is not told again.
        guard !playbackObservers.isEmpty else { return }
        let groups = mixerProcessGroups()
        let capable = capableAudioApps()
        guard groups != lastGroups || capable != lastCapable else { return }
        lastGroups = groups
        lastCapable = capable
        let observers = playbackObservers
        observers.values.forEach { $0() }
    }

    /// Apps sending sound, including helper processes whose own bundle ID is different.
    /// `playing` itself is unchanged. This is only called while the mixer is listening.
    func mixerProcessGroups() -> [PlayingProcessGroup] {
        var objects: [String: [AudioObjectID]] = [:]
        var apps: [String: AudioApp] = [:]
        for process in watched where isRunning(process, &Self.isRunningOutputAddress) {
            guard let app = mixerOwner(of: process), !Self.alwaysOpenApps.contains(app.bundleID) else { continue }
            objects[app.bundleID, default: []].append(process)
            apps[app.bundleID] = app
        }
        let order = playing.map(\.bundleID).filter { apps[$0] != nil }
            + apps.keys.filter { id in !playing.contains { $0.bundleID == id } }.sorted()
        return order.compactMap { id in
            guard let app = apps[id], let ids = objects[id] else { return nil }
            return PlayingProcessGroup(app: app, processObjects: ids.sorted())
        }
    }

    func observePlayback(_ handler: @escaping () -> Void) -> UUID {
        let id = UUID()
        playbackObservers[id] = handler
        return id
    }

    func removePlaybackObserver(_ id: UUID) {
        playbackObservers.removeValue(forKey: id)
        if playbackObservers.isEmpty {
            lastGroups = []
            lastCapable = []
        }
    }

    func observeRecording(_ handler: @escaping () -> Void) -> UUID {
        let id = UUID()
        recordingObservers[id] = handler
        return id
    }

    func removeRecordingObserver(_ id: UUID) {
        recordingObservers.removeValue(forKey: id)
    }

    /// Every app and recognized playback helper with a Core Audio process, playing or not.
    /// Other daemons are left out. Only called while the mixer is listening.
    func capableAudioApps() -> [CapableAudioApp] {
        var objects: [String: [AudioObjectID]] = [:]
        var playingIDs = Set<String>()
        var apps: [String: AudioApp] = [:]
        for process in watched {
            guard let app = mixerOwner(of: process), !Self.alwaysOpenApps.contains(app.bundleID) else { continue }
            apps[app.bundleID] = app
            if isRunning(process, &Self.isRunningOutputAddress) {
                playingIDs.insert(app.bundleID)
                objects[app.bundleID, default: []].append(process)
            }
        }
        return apps.values.map { app in
            CapableAudioApp(app: app, playing: playingIDs.contains(app.bundleID),
                            outputObjects: (objects[app.bundleID] ?? []).sorted())
        }.sorted { lhs, rhs in
            if lhs.playing != rhs.playing { return lhs.playing && !rhs.playing }
            return lhs.app.name.localizedCaseInsensitiveCompare(rhs.app.name) == .orderedAscending
        }
    }

    /// The app a CoreAudio process belongs to. Playback counts only apps with a Dock icon, which
    /// skips background sound such as alerts. Recording also counts menu-bar apps, because
    /// dictation apps like Handy live in the menu bar.
    private func owningApp(of process: AudioObjectID, includeMenuBarApps: Bool = false) -> AudioApp? {
        let pid = processID(of: process)
        guard pid != ownPID else { return nil }
        if bundleID(of: process) == "com.apple.WebKit.GPU" {
            // Safari plays media in a shared WebKit process that can't be traced to its app.
            guard let safari = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.Safari").first else { return nil }
            return AudioApp(bundleID: "com.apple.Safari", name: safari.localizedName ?? "Safari")
        }
        let accepted: Set<NSApplication.ActivationPolicy> = includeMenuBarApps ? [.regular, .accessory] : [.regular]
        var app = NSRunningApplication(processIdentifier: pid)
        if !(app.map { accepted.contains($0.activationPolicy) } ?? false), let owner = responsiblePID?(pid), owner > 0 {
            app = NSRunningApplication(processIdentifier: owner)
        }
        guard let app, accepted.contains(app.activationPolicy), let id = app.bundleIdentifier,
              id != Bundle.main.bundleIdentifier,
              !id.hasPrefix("com.apple.") || Self.mediaApps.contains(id) else { return nil }
        return AudioApp(bundleID: id, name: app.localizedName ?? id)
    }

    /// Like `owningApp`, then the parent process, then a bundle ID such as
    /// `com.spotify.client.helper` matched to the running `com.spotify.client`.
    /// Media detection does not use this, so helpers still don't show up as their own players.
    private func mixerOwner(of process: AudioObjectID) -> AudioApp? {
        let pid = processID(of: process)
        guard pid > 0, pid != ownPID else { return nil }
        let bundle = bundleID(of: process)
        let name = processName(of: pid)
        // Check before activation policy, responsibility and Apple's media whitelist: the
        // Quick Look XPC service has no Dock icon and is often launched by launchd.
        if AudioHelperIdentity.isQuickLook(bundleID: bundle, processName: name) {
            return AudioApp(bundleID: AudioHelperIdentity.quickLookID, name: AudioHelperIdentity.quickLookName)
        }
        if AudioHelperIdentity.isSystemSoundServer(bundleID: bundle, processName: name) { return nil }
        if let app = owningApp(of: process) { return app }
        var cursor = pid
        var seen = Set<pid_t>()
        for _ in 0..<6 {
            guard seen.insert(cursor).inserted else { break }
            if let owner = responsiblePID?(cursor), owner > 0, owner != cursor, let app = dockApp(pid: owner) {
                return app
            }
            guard let parent = parentPID(of: cursor), parent > 1, parent != cursor else { break }
            if let app = dockApp(pid: parent) { return app }
            cursor = parent
        }
        guard let bundle else { return nil }
        guard let match = NSWorkspace.shared.runningApplications.first(where: { running in
            guard running.activationPolicy == .regular, let id = running.bundleIdentifier,
                  id != Bundle.main.bundleIdentifier else { return false }
            return bundle != id && bundle.hasPrefix(id + ".")
        }), let id = match.bundleIdentifier else { return nil }
        return AudioApp(bundleID: id, name: match.localizedName ?? id)
    }

    private func dockApp(pid: pid_t) -> AudioApp? {
        guard let app = NSRunningApplication(processIdentifier: pid),
              app.activationPolicy == .regular,
              let id = app.bundleIdentifier,
              id != Bundle.main.bundleIdentifier,
              !id.hasPrefix("com.apple.") || Self.mediaApps.contains(id) else { return nil }
        return AudioApp(bundleID: id, name: app.localizedName ?? id)
    }

    private func parentPID(of pid: pid_t) -> pid_t? {
        var info = proc_bsdshortinfo()
        let size = Int32(MemoryLayout<proc_bsdshortinfo>.size)
        guard proc_pidinfo(pid, PROC_PIDT_SHORTBSDINFO, 0, &info, size) == size else { return nil }
        let parent = pid_t(info.pbsi_ppid)
        return parent > 1 ? parent : nil
    }

    private func processName(of pid: pid_t) -> String? {
        // PROC_PIDPATHINFO_MAXSIZE is a compound C macro unavailable to Swift.
        var path = [CChar](repeating: 0, count: 4 * Int(MAXPATHLEN))
        let count = proc_pidpath(pid, &path, UInt32(path.count))
        guard count > 0 else { return nil }
        let bytes = path.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }
        return URL(fileURLWithPath: String(decoding: bytes, as: UTF8.self)).lastPathComponent
    }

    // MARK: CoreAudio

    private static func address(_ selector: AudioObjectPropertySelector) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
    }

    private func processObjects() -> [AudioObjectID] { objectList(&Self.processListAddress) }
    private func devices() -> [AudioObjectID] { objectList(&Self.deviceListAddress) }

    private func objectList(_ address: inout AudioObjectPropertyAddress) -> [AudioObjectID] {
        var size: UInt32 = 0
        let system = AudioObjectID(kAudioObjectSystemObject)
        guard AudioObjectGetPropertyDataSize(system, &address, 0, nil, &size) == noErr, size > 0 else { return [] }
        var ids = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(system, &address, 0, nil, &size, &ids) == noErr else { return [] }
        return ids
    }

    private func isRunning(_ process: AudioObjectID, _ address: inout AudioObjectPropertyAddress) -> Bool {
        var value: UInt32 = 0
        var size = UInt32(MemoryLayout<UInt32>.size)
        return AudioObjectGetPropertyData(process, &address, 0, nil, &size, &value) == noErr && value != 0
    }

    private func processID(of process: AudioObjectID) -> pid_t {
        var address = Self.address(kAudioProcessPropertyPID)
        var value: pid_t = 0
        var size = UInt32(MemoryLayout<pid_t>.size)
        AudioObjectGetPropertyData(process, &address, 0, nil, &size, &value)
        return value
    }

    private func bundleID(of process: AudioObjectID) -> String? {
        var address = Self.address(kAudioProcessPropertyBundleID)
        var value: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        guard AudioObjectGetPropertyData(process, &address, 0, nil, &size, &value) == noErr else { return nil }
        return value?.takeRetainedValue() as String?
    }
}
