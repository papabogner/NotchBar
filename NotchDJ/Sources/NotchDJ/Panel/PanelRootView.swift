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
    @EnvironmentObject private var activity: ActivityCenter
    @EnvironmentObject private var now: NowPlayingMonitor
    @Environment(\.djTokens) private var tokens
    @Environment(\.panelMetrics) private var metrics

    var body: some View {
        let size = model.size
        let expanded = model.isExpanded
        let shape = NotchShape(
            topRadius: expanded ? NotchStyle.openTop : NotchStyle.closedTop,
            bottomRadius: expanded ? tokens.panelRadius : (model.isHovering || model.showsPeek ? 12 : NotchStyle.closedBottom)
        )
        ZStack(alignment: .top) {
            if expanded {
                ExpandedPanel()
                    .frame(width: metrics.width, height: metrics.height, alignment: .top)
                    .transition(.opacity.animation(.easeOut(duration: 0.18)))
            } else if !model.hidesPill {
                ClosedNotch()
                    .frame(width: size.width, height: size.height)
                    .transition(.opacity.animation(.easeOut(duration: 0.12)))
            }
        }
        .frame(width: size.width, height: size.height, alignment: .top)
        .background(Color.black)
        .clipShape(shape)
        .shadow(color: .black.opacity(expanded ? 0.32 : 0), radius: 18, y: 10)
        .contentShape(shape)
    }
}

/// Closed notch with live activity wings, privacy dots and an optional peek strip.
private struct ClosedNotch: View {
    @EnvironmentObject private var model: DJModel
    @EnvironmentObject private var now: NowPlayingMonitor
    @EnvironmentObject private var activity: ActivityCenter
    @EnvironmentObject private var prefs: DJPreferences

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                if model.showsWings {
                    leftWing
                        .frame(width: NotchStyle.wing)
                }
                Spacer(minLength: 0)
                privacyDots
                Spacer(minLength: 0)
                if model.showsWings {
                    rightWing
                        .frame(width: NotchStyle.wing)
                }
            }
            .padding(.horizontal, NotchStyle.closedTop + (model.isHovering ? NotchStyle.hoverGrow : 0))
            .frame(height: model.geometry.notchHeight + (model.isHovering ? NotchStyle.hoverDrop : 0))
            if let peek = model.peek {
                PeekStrip(peek: peek)
                    .frame(height: NotchStyle.peekDrop)
                    .transition(.opacity)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .contentShape(Rectangle())
        .onTapGesture {
            if model.peek?.hasActions == true { return }
            model.toggle()
        }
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

    @ViewBuilder
    private var leftWing: some View {
        Group {
            if let artwork = now.artwork, now.entry?.isPlaying == true {
                Image(nsImage: artwork).resizable().aspectRatio(contentMode: .fill)
            } else {
                AppIconView(bundleID: activity.primaryBundleID ?? now.entry?.source.bundleID, size: 20)
            }
        }
        .frame(width: 20, height: 20)
        .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
        .frame(maxWidth: .infinity)
    }

    @ViewBuilder
    private var rightWing: some View {
        Group {
            if activity.playingCount > 1 {
                Text(verbatim: "\(activity.playingCount)")
                    .font(.system(size: 11, weight: .bold, design: .rounded))
                    .foregroundStyle(.white.opacity(0.85))
            } else {
                LevelBarsView(animated: prefs.animateLevelBars && activity.hasLiveAudio)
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
    @EnvironmentObject private var model: DJModel

    var body: some View {
        HStack(spacing: 8) {
            if let symbol = peek.symbol {
                Image(systemName: symbol)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.8))
            }
            VStack(alignment: .leading, spacing: 1) {
                Text(verbatim: peek.title)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                if !peek.subtitle.isEmpty {
                    Text(verbatim: peek.subtitle)
                        .font(.system(size: 9, weight: .medium))
                        .foregroundStyle(.white.opacity(0.65))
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
                .foregroundStyle(.white)
                .padding(.horizontal, 7)
                .padding(.vertical, 3)
                .background(Color.white.opacity(0.15), in: Capsule())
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
            .padding(.horizontal, metrics.padding + NotchStyle.openTop)
            .padding(.top, metrics.padding * 0.7)
            .padding(.bottom, metrics.padding)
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
            case .system: SystemView().transition(slide)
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
