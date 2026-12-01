import AppKit
import Combine
import SwiftUI

enum PanelTab: String, CaseIterable, Identifiable, Sendable {
    case home, mixer, dj
    var id: String { rawValue }

    var title: String {
        switch self {
        case .home: return String(localized: "HOME")
        case .mixer: return String(localized: "MIXER")
        case .dj: return String(localized: "DJ")
        }
    }

    var order: Int {
        switch self {
        case .home: return 0
        case .mixer: return 1
        case .dj: return 2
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
    /// Opened because Settings or a picker changed the look. Collapses after idle.
    @Published private(set) var appearancePreview = false

    /// A menu from the panel is open. The panel stays open while it tracks.
    var menuOpen = false
    /// True while the pointer rests on a peek with actions, so auto-dismiss pauses.
    var peekHovered = false
    /// DJWindow sets this so appearance preview can ask whether the pointer is over the notch.
    var pointerInsideCheck: (@MainActor () -> Bool)?

    let mixer: AppVolumeMixer
    let now: NowPlayingMonitor
    let prefs: DJPreferences
    let permissions: PermissionCenter
    let network: NetworkDevices
    let activity: ActivityCenter

    var onShowSettings: (@MainActor () -> Void)?
    var onShowOnboarding: (@MainActor () -> Void)?

    private var peekWork: DispatchWorkItem?
    private var appearanceWork: DispatchWorkItem?
    private var appearanceDebounce: DispatchWorkItem?
    private var activityBag: AnyCancellable?
    private var deckBag: AnyCancellable?
    private var sleepTask: Task<Void, Never>?
    private var sleepRestoreVolume: Float?
    private var outputToken: UUID?
    private var previousOutput: AudioOutput?
    private var volumeLimitToken: UUID?
    private let systemAudio: SystemAudio?
    private let isPreview: Bool

    init(mixer: AppVolumeMixer, now: NowPlayingMonitor, prefs: DJPreferences, permissions: PermissionCenter,
         network: NetworkDevices? = nil, activity: ActivityCenter? = nil,
         systemAudio: SystemAudio? = nil, preview: Bool = false) {
        self.mixer = mixer
        self.now = now
        self.prefs = prefs
        self.permissions = permissions
        self.network = network ?? NetworkDevices()
        self.activity = activity ?? ActivityCenter(now: now, preview: preview)
        self.systemAudio = systemAudio
        isPreview = preview
        if !preview {
            deckBag = now.$entries.sink { [weak mixer] entries in
                let preferred = MediaSource.scriptable.first { entries[$0.bundleID]?.isPlaying == true }
                mixer?.setPreferredDeckApp(preferred?.bundleID)
            }
            wireActivity()
            wireOutputToasts()
            wireVolumeLimit()
            prefs.onCustomization = { [weak self] in self?.noteCustomization() }
        }
    }

    var metrics: PanelMetrics {
        PanelMetrics.make(prefs.panelSize, screen: screenSize, notchHeight: geometry.notchHeight)
    }

    /// Artwork / icon and level bars beside a closed notch while something is live.
    var showsWings: Bool {
        guard !isExpanded && !hidesPill else { return false }
        if peek != nil { return true }
        if prefs.notchProfile == .minimal && !isHovering && peek == nil {
            // Minimal stays a line until there is activity or hover.
            guard prefs.activityInNotch else { return now.entry?.isPlaying == true }
            return activity.hasLiveAudio || now.entry?.isPlaying == true
        }
        guard prefs.activityInNotch else { return now.entry?.isPlaying == true }
        return activity.hasLiveAudio || now.entry?.isPlaying == true
    }

    var showsPeek: Bool { peek != nil && !isExpanded && !hidesPill }

    /// Gap above a floating island / minimal pill inside the canvas.
    var closedTopInset: CGFloat {
        guard !isExpanded else { return 0 }
        switch prefs.notchProfile {
        case .island: return NotchStyle.islandDrop
        case .minimal: return showsWings || isHovering || showsPeek ? NotchStyle.islandDrop : 2
        case .classic, .wide: return 0
        }
    }

    /// The shape's size. Closed size depends on the notch profile.
    var size: CGSize {
        if isExpanded {
            let metrics = metrics
            return CGSize(width: metrics.width, height: metrics.height)
        }
        if hidesPill { return CGSize(width: geometry.notchWidth, height: 0) }
        let peekExtra: CGFloat = showsPeek ? NotchStyle.peekDrop : 0
        switch prefs.notchProfile {
        case .classic:
            let wings = showsWings ? NotchStyle.wing * 2 : 0
            let grow = isHovering ? NotchStyle.hoverGrow * 2 : 0
            return CGSize(width: geometry.notchWidth + NotchStyle.closedTop * 2 + wings + grow,
                          height: geometry.notchHeight + (isHovering ? NotchStyle.hoverDrop : 0) + peekExtra)
        case .island:
            let active = showsWings || isHovering || showsPeek
            let width = (active ? NotchStyle.islandActiveWidth : NotchStyle.islandIdleWidth)
                + (isHovering ? 10 : 0)
            let height = NotchStyle.islandHeight + (isHovering ? 2 : 0) + peekExtra
            return CGSize(width: width, height: height)
        case .minimal:
            if showsWings || isHovering || showsPeek {
                let width = NotchStyle.islandActiveWidth + (isHovering ? 8 : 0)
                return CGSize(width: width, height: NotchStyle.islandHeight + peekExtra)
            }
            return CGSize(width: NotchStyle.minimalIdleWidth, height: NotchStyle.minimalIdleHeight)
        case .wide:
            let wings = showsWings ? NotchStyle.wing * 2 : 0
            let grow = isHovering ? NotchStyle.hoverGrow * 2 : 0
            let width = geometry.notchWidth + NotchStyle.wideExtra + wings + grow
            return CGSize(width: width,
                          height: geometry.notchHeight + (isHovering ? NotchStyle.hoverDrop : 0) + peekExtra)
        }
    }

    /// Shape kind and radii for the current open / closed state.
    var shapeSpec: (kind: NotchShape.Kind, top: CGFloat, bottom: CGFloat) {
        if isExpanded {
            let radius = prefs.tokens.panelRadius
            return (.floating, radius, radius)
        }
        switch prefs.notchProfile {
        case .classic, .wide:
            let bottom = isHovering || showsPeek ? 12 : NotchStyle.closedBottom
            return (.attached, NotchStyle.closedTop, bottom)
        case .island:
            let r = size.height / 2
            return (.floating, r, r)
        case .minimal:
            if showsWings || isHovering || showsPeek {
                let r = size.height / 2
                return (.floating, r, r)
            }
            return (.floating, 1.5, 1.5)
        }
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
        permissions.refresh()
        now.refresh()
    }

    func close() {
        guard isExpanded else { return }
        appearancePreview = false
        appearanceWork?.cancel()
        appearanceWork = nil
        withAnimation(Motion.openClose) {
            isExpanded = false
        }
        highlightedStrip = nil
        mixer.setPanelVisible(false)
        network.setPanelVisible(false)
    }

    /// Settings or a template / notch control changed — open for a live look, then collapse.
    func noteCustomization() {
        guard !isPreview else { return }
        appearanceDebounce?.cancel()
        let work = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.appearancePreview = true
                if !self.isExpanded { self.open() }
                self.scheduleAppearanceCollapse()
            }
        }
        appearanceDebounce = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12, execute: work)
    }

    private func scheduleAppearanceCollapse() {
        appearanceWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated {
                guard let self, self.appearancePreview else { return }
                if self.pointerInsideCheck?() == true || self.menuOpen {
                    self.scheduleAppearanceCollapse()
                    return
                }
                self.appearancePreview = false
                self.close()
            }
        }
        appearanceWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 2, execute: work)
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
        tabDirection = next.order > tab.order ? 1 : -1
        if next != .mixer { highlightedStrip = nil }
        if animated {
            withAnimation(Motion.tab) { tab = next }
        } else {
            tab = next
        }
    }

    var visibleTabs: [PanelTab] { PanelTab.allCases }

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
            dismissPeek()
        case .switchBack:
            if let uid = peek.previousOutputUID {
                systemAudio?.setDefaultOutput(uid: uid)
            }
            dismissPeek()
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
}
