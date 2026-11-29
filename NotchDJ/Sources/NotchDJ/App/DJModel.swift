import AppKit
import Combine
import SwiftUI

enum PanelTab: String, CaseIterable, Identifiable, Sendable {
    case home, mixer, dj, system
    var id: String { rawValue }

    var title: String {
        switch self {
        case .home: return String(localized: "HOME")
        case .mixer: return String(localized: "MIXER")
        case .dj: return String(localized: "DJ")
        case .system: return String(localized: "SYSTEM")
        }
    }

    /// SF Symbol when the tab is drawn as an icon (SYSTEM), otherwise nil.
    var symbol: String? {
        switch self {
        case .system: return "gauge.with.dots.needle.33percent"
        default: return nil
        }
    }

    var order: Int {
        switch self {
        case .home: return 0
        case .mixer: return 1
        case .dj: return 2
        case .system: return 3
        }
    }
}

/// Sizes of the closed notch. See docs/DESIGN.md, "Sizes".
enum NotchStyle {
    static let closedTop: CGFloat = 6
    static let closedBottom: CGFloat = 10
    static let openTop: CGFloat = 14
    static let wing: CGFloat = 34
    static let hoverGrow: CGFloat = 12
    static let hoverDrop: CGFloat = 3
    /// Extra height while a peek is showing under the closed notch.
    static let peekDrop: CGFloat = 36
}

/// Open or closed, which tab, and how big. The panel views observe this, the mixer, now
/// playing and the preferences separately, so a change in one doesn't redraw the others.
@MainActor
final class DJModel: ObservableObject {
    @Published private(set) var isExpanded = false
    @Published var isHovering = false
    @Published var geometry = NotchGeometry.fallback
    @Published var screenSize = CGSize(width: 1512, height: 982)
    /// Kept for the session, so the panel reopens where you left it. HOME at launch.
    @Published private(set) var tab: PanelTab = .home
    /// +1 when the new tab is to the right of the old one, for the slide.
    @Published private(set) var tabDirection: CGFloat = 1
    /// The MIXER strip to point out after a click on HOME.
    @Published var highlightedStrip: String?
    /// No notch on this screen and the menu bar icon is showing, so the pill isn't drawn.
    @Published var hidesPill = false
    @Published private(set) var peek: NotchPeek?
    /// Sleep timer remaining, nil when idle.
    @Published private(set) var sleepRemaining: TimeInterval?
    @Published private(set) var sleepLabel: String?

    /// A menu from the panel is open. The panel stays open while it tracks.
    var menuOpen = false
    /// True while the pointer rests on a peek with actions, so auto-dismiss pauses.
    var peekHovered = false

    let mixer: AppVolumeMixer
    let now: NowPlayingMonitor
    let prefs: DJPreferences
    let permissions: PermissionCenter
    let network: NetworkDevices
    let activity: ActivityCenter
    let system: SystemMonitor

    var onShowSettings: (@MainActor () -> Void)?
    var onShowOnboarding: (@MainActor () -> Void)?

    private var peekWork: DispatchWorkItem?
    private var activityBag: AnyCancellable?
    private var sleepTask: Task<Void, Never>?
    private var sleepRestoreVolume: Float?
    private var outputToken: UUID?
    private var previousOutput: AudioOutput?
    private var volumeLimitToken: UUID?
    private let systemAudio: SystemAudio?
    private let isPreview: Bool

    init(mixer: AppVolumeMixer, now: NowPlayingMonitor, prefs: DJPreferences, permissions: PermissionCenter,
         network: NetworkDevices? = nil, activity: ActivityCenter? = nil, system: SystemMonitor? = nil,
         systemAudio: SystemAudio? = nil, preview: Bool = false) {
        self.mixer = mixer
        self.now = now
        self.prefs = prefs
        self.permissions = permissions
        self.network = network ?? NetworkDevices()
        self.activity = activity ?? ActivityCenter(now: now, preview: preview)
        self.system = system ?? SystemMonitor(preview: preview)
        self.systemAudio = systemAudio
        isPreview = preview
        if !preview {
            wireActivity()
            wireOutputToasts()
            wireVolumeLimit()
            wireSystemAlerts()
        }
    }

    var metrics: PanelMetrics {
        PanelMetrics.make(prefs.panelSize, screen: screenSize, notchHeight: geometry.notchHeight)
    }

    /// Artwork / icon and level bars beside a closed notch while something is live.
    var showsWings: Bool {
        guard !isExpanded && !hidesPill else { return false }
        if peek != nil { return true }
        guard prefs.activityInNotch else { return now.entry?.isPlaying == true }
        return activity.hasLiveAudio || now.entry?.isPlaying == true
    }

    var showsPeek: Bool { peek != nil && !isExpanded && !hidesPill }

    /// The shape's size. Closed and idle, its body is exactly the hardware notch.
    var size: CGSize {
        if isExpanded {
            let metrics = metrics
            return CGSize(width: metrics.width, height: metrics.height)
        }
        if hidesPill { return CGSize(width: geometry.notchWidth, height: 0) }
        let wings = showsWings ? NotchStyle.wing * 2 : 0
        let grow = isHovering ? NotchStyle.hoverGrow * 2 : 0
        let peekExtra: CGFloat = showsPeek ? NotchStyle.peekDrop : 0
        return CGSize(width: geometry.notchWidth + NotchStyle.closedTop * 2 + wings + grow,
                      height: geometry.notchHeight + (isHovering ? NotchStyle.hoverDrop : 0) + peekExtra)
    }

    // MARK: Open and close

    func open(_ tab: PanelTab? = nil) {
        if let tab { select(tab, animated: isExpanded) }
        guard !isExpanded else { return }
        dismissPeek(animated: false)
        withAnimation(Motion.openClose) {
            isExpanded = true
            isHovering = false
        }
        let playing = now.entry?.isPlaying == true ? now.entry?.source.bundleID : nil
        mixer.setPreferredDeckApp(playing)
        mixer.setPanelVisible(true)
        network.setPanelVisible(true)
        system.setVisible(prefs.systemGlance && (self.tab == .system), alertsEnabled: prefs.systemAlerts)
        permissions.refresh()
        now.refresh()
    }

    func close() {
        guard isExpanded else { return }
        withAnimation(Motion.openClose) {
            isExpanded = false
        }
        highlightedStrip = nil
        mixer.setPanelVisible(false)
        network.setPanelVisible(false)
        system.setVisible(false, alertsEnabled: prefs.systemAlerts)
    }

    func toggle() {
        isExpanded ? close() : open()
    }

    /// ⌃⌥M. Opens MIXER, or flips between MIXER and DJ when the panel is open.
    func mixerKey() {
        guard isExpanded else {
            open(.mixer)
            return
        }
        select(tab == .mixer ? .dj : .mixer)
    }

    func select(_ next: PanelTab, animated: Bool = true) {
        guard next != tab else { return }
        if next == .system && !prefs.systemGlance { return }
        tabDirection = next.order > tab.order ? 1 : -1
        if next != .mixer { highlightedStrip = nil }
        if animated {
            withAnimation(Motion.tab) { tab = next }
        } else {
            tab = next
        }
        if isExpanded {
            system.setVisible(prefs.systemGlance && next == .system, alertsEnabled: prefs.systemAlerts)
        }
    }

    /// Visible tabs: SYSTEM is omitted when the glance is off.
    var visibleTabs: [PanelTab] {
        PanelTab.allCases.filter { $0 != .system || prefs.systemGlance }
    }

    /// From a HOME card: MIXER with that strip pointed out.
    func showStrip(_ id: String) {
        highlightedStrip = id
        select(.mixer)
    }

    // MARK: Peeks

    func showPeek(_ next: NotchPeek) {
        guard !isPreview else { return }
        if let current = peek, current.priority > next.priority { return }
        peekWork?.cancel()
        withAnimation(Motion.hover ?? .easeOut(duration: 0.15)) {
            peek = next
        }
        schedulePeekDismiss()
    }

    func dismissPeek(animated: Bool = true) {
        peekWork?.cancel()
        peekWork = nil
        peekHovered = false
        guard peek != nil else { return }
        if animated, let animation = Motion.hover {
            withAnimation(animation) { peek = nil }
        } else if animated {
            withAnimation(.easeOut(duration: 0.12)) { peek = nil }
        } else {
            peek = nil
        }
    }

    func setPeekHovered(_ on: Bool) {
        peekHovered = on
        if on {
            peekWork?.cancel()
            peekWork = nil
        } else {
            schedulePeekDismiss()
        }
    }

    func handlePeekAction(_ action: NotchPeek.Action) {
        guard let peek else { return }
        switch action {
        case .ignore:
            if let bundleID = peek.bundleID {
                system.ignoreAlert(bundleID: bundleID)
            }
            dismissPeek()
        case .quit:
            if let bundleID = peek.bundleID {
                system.quit(bundleID: bundleID, force: false)
            }
            dismissPeek()
        case .switchBack:
            if let uid = peek.previousOutputUID {
                systemAudio?.setDefaultOutput(uid: uid)
            }
            dismissPeek()
        case .openSystem:
            open(.system)
        }
    }

    private func schedulePeekDismiss() {
        guard let peek, !peekHovered else { return }
        peekWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated {
                guard let self, !self.peekHovered else { return }
                self.dismissPeek()
            }
        }
        peekWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + peek.autoDismiss, execute: work)
    }

    // MARK: Sleep timer

    func startSleepTimer(minutes: Int) {
        cancelSleepTimer(restore: false)
        let total = TimeInterval(minutes * 60)
        sleepRemaining = total
        sleepLabel = String(localized: "Sleep in \(minutes) min")
        let model = self
        sleepTask = Task { @MainActor in
            var left = total
            while left > 0 {
                try? await Task.sleep(for: .seconds(1), tolerance: .milliseconds(200))
                if Task.isCancelled { return }
                left -= 1
                model.sleepRemaining = left
                let mins = Int((left / 60).rounded(.up))
                model.sleepLabel = mins > 0
                    ? String(localized: "Sleep in \(mins) min")
                    : String(localized: "Sleeping…")
            }
            await model.fireSleepTimer()
        }
    }

    func startSleepTimerEndOfTrack() {
        guard let entry = now.entry, entry.hasTimeline, entry.isPlaying else {
            startSleepTimer(minutes: 15)
            return
        }
        let left = max(1, entry.duration - entry.elapsed(at: Date()))
        cancelSleepTimer(restore: false)
        sleepRemaining = left
        sleepLabel = String(localized: "Sleep at end of track")
        let model = self
        sleepTask = Task { @MainActor in
            try? await Task.sleep(for: .seconds(left), tolerance: .seconds(0.5))
            if Task.isCancelled { return }
            await model.fireSleepTimer()
        }
    }

    func cancelSleepTimer(restore: Bool = true) {
        sleepTask?.cancel()
        sleepTask = nil
        sleepRemaining = nil
        sleepLabel = nil
        if restore, let volume = sleepRestoreVolume {
            systemAudio?.setVolume(volume)
            sleepRestoreVolume = nil
        }
    }

    private func fireSleepTimer() async {
        sleepLabel = String(localized: "Sleeping…")
        if let audio = systemAudio {
            sleepRestoreVolume = audio.volume
            let start = audio.volume
            for step in 1...20 {
                if Task.isCancelled { return }
                audio.setVolume(start * Float(20 - step) / 20)
                try? await Task.sleep(for: .milliseconds(150))
            }
            audio.setVolume(0)
        }
        now.togglePlay()
        // Pause Spotify/Music if still going.
        if now.entry?.isPlaying == true { now.togglePlay() }
        sleepRemaining = nil
        sleepLabel = nil
        sleepTask = nil
        showPeek(NotchPeek(kind: .notice, title: String(localized: "Sleep timer finished"),
                           subtitle: String(localized: "Playback paused"), symbol: "moon.zzz.fill"))
    }

    // MARK: Permission

    /// The banner's Allow button. Asks macOS once; after a refusal it opens System Settings.
    /// Without the private request call, the next tap shows the system prompt instead.
    func allowCapture() {
        switch permissions.capture {
        case .authorized:
            mixer.acceptExplanation()
        case .denied:
            permissions.openCaptureSettings()
        case .notDetermined, .unknown:
            if permissions.usesFallback {
                mixer.acceptExplanation()
            } else {
                permissions.requestCapture()
            }
        }
    }

    func showSettings() { onShowSettings?() }
    func showOnboarding() { onShowOnboarding?() }

    // MARK: Wiring

    private func wireActivity() {
        activity.start()
        let model = self
        activityBag = activity.$newestBundleID
            .compactMap { $0 }
            .sink { bundleID in
                DispatchQueue.main.async {
                    MainActor.assumeIsolated { model.considerSourcePeek(bundleID) }
                }
            }
    }

    private func considerSourcePeek(_ bundleID: String) {
        guard prefs.sourcePeeks, prefs.activityInNotch else { return }
        guard activity.shouldPeek(for: bundleID, panelOpen: isExpanded) else { return }
        let name = MixerDisplayName.short(bundleID: bundleID,
                                          fallback: activity.playing.first { $0.bundleID == bundleID }?.name ?? bundleID)
        showPeek(NotchPeek(kind: .source, title: name, subtitle: String(localized: "Started playing"),
                           symbol: "speaker.wave.2.fill", bundleID: bundleID))
        activity.notePeekShown(for: bundleID)
    }

    private func wireOutputToasts() {
        guard let audio = systemAudio else { return }
        outputToken = audio.addOutputHandler { [weak self] previous, current in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.applyVolumeLimitIfNeeded()
                guard self.prefs.outputToasts, let previous else { return }
                let previousUID = self.systemAudio?.outputDevices().first { $0.objectID == previous.id }?.uid
                self.previousOutput = previous
                self.showPeek(NotchPeek(kind: .output, title: current.name,
                                        subtitle: String(localized: "Output changed"),
                                        symbol: current.symbol,
                                        actions: previousUID == nil ? [] : [.switchBack],
                                        previousOutputUID: previousUID))
            }
        }
    }

    private func wireVolumeLimit() {
        guard let audio = systemAudio else { return }
        volumeLimitToken = audio.addVolumeHandler { [weak self] _, _ in
            MainActor.assumeIsolated { self?.applyVolumeLimitIfNeeded() }
        }
        applyVolumeLimitIfNeeded()
    }

    func applyVolumeLimitIfNeeded() {
        guard prefs.volumeLimitEnabled, let audio = systemAudio else { return }
        if prefs.volumeLimitHeadphonesOnly {
            // Headphones / Bluetooth / AirPlay: transport or symbol heuristic.
            let output = audio.outputName.lowercased()
            let symbol = audio.outputSymbol
            let headphones = symbol.contains("headphone") || symbol.contains("airpods")
                || symbol.contains("earbuds") || symbol.contains("beats")
                || output.contains("headphone") || output.contains("airpods")
            if !headphones { return }
        }
        let cap = Float(prefs.volumeLimitValue)
        if audio.volume > cap + 0.01 {
            audio.setVolume(cap)
        }
    }

    private func wireSystemAlerts() {
        system.onAlert = { [weak self] peek in
            self?.showPeek(peek)
        }
        system.setVisible(false, alertsEnabled: prefs.systemAlerts)
        system.prefs = prefs
    }
}
