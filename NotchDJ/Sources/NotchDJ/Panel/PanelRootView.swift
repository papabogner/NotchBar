import AppKit
import SwiftUI

private struct HeroNamespaceKey: EnvironmentKey {
    static var defaultValue: Namespace.ID? { nil }
}

extension EnvironmentValues {
    /// Shared by HOME and DJ so the playing artwork moves between them.
    var heroNamespace: Namespace.ID? {
        get { self[HeroNamespaceKey.self] }
        set { self[HeroNamespaceKey.self] = newValue }
    }
}

extension View {
    @ViewBuilder
    func hero(_ id: String, _ namespace: Namespace.ID?, enabled: Bool = true) -> some View {
        if let namespace, enabled {
            matchedGeometryEffect(id: id, in: namespace)
        } else {
            self
        }
    }
}

/// The whole notch window: the closed notch or the open panel, in the chosen template.
struct PanelRootView: View {
    @ObservedObject var model: DJModel
    @ObservedObject var prefs: DJPreferences

    var body: some View {
        let tokens = prefs.tokens
        VStack(spacing: 0) {
            NotchBody()
            Spacer(minLength: 0)
        }
        .frame(width: DJWindow.canvas.width, height: DJWindow.canvas.height, alignment: .top)
        .environment(\.djTokens, tokens)
        .environment(\.panelMetrics, model.metrics)
        .environment(\.colorScheme, tokens.isDark ? .dark : .light)
    }
}

private struct NotchBody: View {
    @EnvironmentObject private var model: DJModel
    @EnvironmentObject private var prefs: DJPreferences
    @Environment(\.djTokens) private var tokens
    @Environment(\.panelMetrics) private var metrics
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var breath = false

    var body: some View {
        let size = model.size
        let inset = model.closedTopInset
        let expanded = model.isExpanded
        let spec = model.shapeSpec
        let shape = NotchShape(kind: spec.kind, topRadius: spec.top, bottomRadius: spec.bottom)
        let chrome = NotchChrome.resolve(prefs: prefs, tokens: tokens)
        let live = model.showsWings && !expanded && prefs.notchProfile == .island && !reduceMotion

        VStack(spacing: 0) {
            if inset > 0 { Color.clear.frame(height: inset) }
            ZStack(alignment: .top) {
                if expanded {
                    ExpandedPanel()
                        .frame(width: metrics.width, height: metrics.height, alignment: .top)
                        .transition(.opacity.animation(.easeOut(duration: reduceMotion ? 0.1 : 0.18)))
                } else if !model.hidesPill {
                    ClosedNotch(chrome: chrome)
                        .frame(width: size.width, height: size.height)
                        .transition(.opacity.animation(.easeOut(duration: 0.12)))
                }
            }
            .frame(width: size.width, height: size.height, alignment: .top)
            .background { notchFill(chrome) }
            .background {
                // Seal the full panel independently of the content/chrome fade. The
                // window stays transparent only outside the rounded notch silhouette.
                Color.black
                    .opacity(expanded ? 1 : 0)
                    .animation(nil, value: expanded)
            }
            .clipShape(shape)
            .overlay {
                if prefs.notchBorder && !expanded {
                    shape.stroke(chrome.border, lineWidth: 1)
                }
            }
            .shadow(color: shadowColor(expanded: expanded, chrome: chrome),
                    radius: expanded ? 18 : (prefs.notchShadow ? 10 : 0),
                    y: expanded ? 10 : (prefs.notchShadow ? 4 : 0))
            .scaleEffect(live && breath ? 1.025 : 1)
            .contentShape(shape)
            .onAppear { breathe(live) }
            .onChange(of: live) { _, on in breathe(on) }
        }
        .frame(width: size.width, height: size.height + inset, alignment: .top)
        .animation(Motion.openClose, value: expanded)
        .animation(Motion.hover, value: model.isHovering)
        .animation(Motion.openClose, value: prefs.notchProfile)
    }

    @ViewBuilder
    private func notchFill(_ chrome: NotchChrome) -> some View {
        if model.isExpanded {
            tokens.panel
        } else if chrome.usesGradient {
            LinearGradient(colors: [chrome.fill, chrome.secondaryFill], startPoint: .topLeading, endPoint: .bottomTrailing)
        } else {
            chrome.fill
        }
    }

    private func shadowColor(expanded: Bool, chrome: NotchChrome) -> Color {
        if expanded { return .black.opacity(0.32) }
        guard prefs.notchShadow else { return .clear }
        return prefs.notchBorder ? chrome.border.opacity(0.45) : .black.opacity(0.35)
    }

    private func breathe(_ on: Bool) {
        guard on else {
            withAnimation(.easeInOut(duration: 0.2)) { breath = false }
            return
        }
        withAnimation(.easeInOut(duration: 2.4).repeatForever(autoreverses: true)) { breath = true }
    }
}

/// Closed notch with live activity wings, privacy dots and an optional peek strip.
private struct ClosedNotch: View {
    let chrome: NotchChrome

    @EnvironmentObject private var model: DJModel
    @EnvironmentObject private var now: NowPlayingMonitor
    @EnvironmentObject private var activity: ActivityCenter
    @EnvironmentObject private var prefs: DJPreferences
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var pressed = false

    private var isLine: Bool {
        prefs.notchProfile == .minimal && !model.showsWings && !model.isHovering && !model.showsPeek
    }

    var body: some View {
        Group {
            if isLine {
                Capsule()
                    .fill(chrome.content.opacity(0.35))
                    .frame(width: 36, height: 2)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                VStack(spacing: 0) {
                    HStack(spacing: 0) {
                        if model.showsWings {
                            leftWing
                                .frame(width: wingWidth)
                        }
                        Spacer(minLength: 0)
                        privacyDots
                        Spacer(minLength: 0)
                        if model.showsWings {
                            rightWing
                                .frame(width: wingWidth)
                        }
                    }
                    .padding(.horizontal, horizontalPad)
                    .frame(maxHeight: .infinity)
                    if let peek = model.peek {
                        PeekStrip(peek: peek, content: chrome.content)
                            .frame(height: NotchStyle.peekDrop)
                            .transition(.opacity)
                    }
                }
            }
        }
        .foregroundStyle(chrome.content)
        .scaleEffect(pressed && !reduceMotion ? 0.97 : 1)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .contentShape(Rectangle())
        .onTapGesture {
            if model.peek?.hasActions == true { return }
            model.toggle()
        }
        .onLongPressGesture(minimumDuration: 0, pressing: { pressing in
            withAnimation(.easeOut(duration: 0.12)) { pressed = pressing }
        }, perform: {})
        .onHover { hovering in
            if model.peek?.hasActions == true {
                model.setPeekHovered(hovering)
            }
        }
        .contextMenu { PanelMenuItems() }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: "Notch DJ"))
        .accessibilityHint(Text("Opens the mixer"))
        .accessibilityAddTraits(.isButton)
    }

    private var wingWidth: CGFloat {
        switch prefs.notchProfile {
        case .island, .minimal: return 28
        case .classic, .wide: return NotchStyle.wing
        }
    }

    private var horizontalPad: CGFloat {
        switch prefs.notchProfile {
        case .island, .minimal: return 10
        case .classic, .wide: return NotchStyle.closedTop + (model.isHovering ? NotchStyle.hoverGrow : 0)
        }
    }

    @ViewBuilder
    private var leftWing: some View {
        Group {
            if let artwork = now.artwork, now.entry?.isPlaying == true {
                Image(nsImage: artwork).resizable().aspectRatio(contentMode: .fill)
                    .transition(.opacity)
            } else {
                AppIconView(bundleID: activity.primaryBundleID ?? now.entry?.source.bundleID, size: 18)
                    .transition(.opacity)
            }
        }
        .frame(width: 18, height: 18)
        .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.25), value: now.artwork != nil)
        .frame(maxWidth: .infinity)
    }

    @ViewBuilder
    private var rightWing: some View {
        Group {
            if activity.playingCount > 1 {
                Text(verbatim: "\(activity.playingCount)")
                    .font(.system(size: 11, weight: .bold, design: .rounded))
                    .foregroundStyle(chrome.content.opacity(0.9))
            } else {
                LevelBarsView(animated: prefs.animateLevelBars && activity.hasLiveAudio,
                              tint: chrome.content)
                    .frame(width: 18, height: 14)
            }
        }
        .frame(maxWidth: .infinity)
    }

    @ViewBuilder
    private var privacyDots: some View {
        if prefs.privacyIndicators && (activity.microphoneOn || activity.cameraOn) {
            HStack(spacing: 4) {
                if activity.microphoneOn {
                    Circle().fill(Color.green).frame(width: 6, height: 6)
                }
                if activity.cameraOn {
                    Circle().fill(Color.green).frame(width: 6, height: 6)
                }
            }
            .accessibilityLabel(Text(privacyLabel))
        }
    }

    private var privacyLabel: String {
        switch (activity.microphoneOn, activity.cameraOn) {
        case (true, true): return String(localized: "Microphone and camera in use")
        case (true, false): return String(localized: "Microphone in use")
        case (false, true): return String(localized: "Camera in use")
        case (false, false): return ""
        }
    }
}

private struct PeekStrip: View {
    let peek: NotchPeek
    var content: Color = .white
    @EnvironmentObject private var model: DJModel

    var body: some View {
        HStack(spacing: 8) {
            if let symbol = peek.symbol {
                Image(systemName: symbol)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(content.opacity(0.8))
            }
            VStack(alignment: .leading, spacing: 1) {
                Text(verbatim: peek.title)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(content)
                    .lineLimit(1)
                if !peek.subtitle.isEmpty {
                    Text(verbatim: peek.subtitle)
                        .font(.system(size: 9, weight: .medium))
                        .foregroundStyle(content.opacity(0.65))
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 0)
            ForEach(peek.actions, id: \.self) { action in
                Button(peek.title(for: action)) {
                    model.handlePeekAction(action)
                }
                .buttonStyle(.plain)
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(content)
                .padding(.horizontal, 7)
                .padding(.vertical, 3)
                .background(content.opacity(0.15), in: Capsule())
            }
        }
        .padding(.horizontal, 14)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// Settings, Onboarding and Quit, for right-clicks on the notch and the top bar.
struct PanelMenuItems: View {
    @EnvironmentObject private var model: DJModel
    @EnvironmentObject private var mixer: AppVolumeMixer

    var body: some View {
        Button("Settings…") { model.showSettings() }
        Button("Show Onboarding…") { model.showOnboarding() }
        Divider()
        Menu(String(localized: "Output")) {
            ForEach(mixer.outputDevices()) { device in
                Button(device.name) { mixer.setSystemOutput(uid: device.uid) }
            }
        }
        Menu(String(localized: "Sleep timer")) {
            Button(String(localized: "15 minutes")) { model.startSleepTimer(minutes: 15) }
            Button(String(localized: "30 minutes")) { model.startSleepTimer(minutes: 30) }
            Button(String(localized: "45 minutes")) { model.startSleepTimer(minutes: 45) }
            Button(String(localized: "60 minutes")) { model.startSleepTimer(minutes: 60) }
            Button(String(localized: "End of track")) { model.startSleepTimerEndOfTrack() }
            if model.sleepRemaining != nil {
                Divider()
                Button(String(localized: "Cancel timer")) { model.cancelSleepTimer() }
            }
        }
        Divider()
        Button("Quit Notch DJ") { NSApp.terminate(nil) }
    }
}

private struct ExpandedPanel: View {
    @EnvironmentObject private var model: DJModel
    @EnvironmentObject private var mixer: AppVolumeMixer
    @Environment(\.djTokens) private var tokens
    @Environment(\.panelMetrics) private var metrics
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var hero

    var body: some View {
        VStack(spacing: 0) {
            PanelTopBar()
                .frame(height: metrics.header)
            VStack(spacing: 10) {
                PermissionBanner()
                tabContent
            }
            .padding(.horizontal, (model.tab == .home ? 12 : metrics.padding) + NotchStyle.openTop)
            .padding(.top, model.tab == .home ? 8 : metrics.padding * 0.7)
            .padding(.bottom, model.tab == .home ? 12 : metrics.padding)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        }
        .background(tokens.panel)
        .foregroundStyle(tokens.text)
        .environment(\.metersLive, mixer.liveMeters && mixer.capture == .authorized)
        .environment(\.heroNamespace, reduceMotion ? nil : hero)
    }

    private var tabContent: some View {
        ZStack {
            switch model.tab {
            case .home: HomeView().transition(slide)
            case .mixer: MixerView().transition(slide)
            case .dj: DJTab().transition(slide)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var slide: AnyTransition {
        guard !reduceMotion else { return .opacity }
        let direction = model.tabDirection
        return .asymmetric(insertion: .opacity.combined(with: .offset(x: 12 * direction)),
                           removal: .opacity.combined(with: .offset(x: -12 * direction)))
    }
}

/// The DJ tab in the chosen template's layout.
private struct DJTab: View {
    @EnvironmentObject private var prefs: DJPreferences

    var body: some View {
        prefs.template.template.makeDJView()
    }
}
