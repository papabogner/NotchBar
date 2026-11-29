import AppKit
import SwiftUI

/// The first tab: what is playing, the master volume and output, and the apps making sound.
struct HomeView: View {
    @Environment(\.panelMetrics) private var metrics

    var body: some View {
        ViewThatFits(in: .vertical) {
            overview.fixedSize(horizontal: false, vertical: true)
            ScrollView(.vertical, showsIndicators: false) {
                overview.fixedSize(horizontal: false, vertical: true)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    private var overview: some View {
        VStack(spacing: metrics.gap) {
            HStack(alignment: .top, spacing: metrics.gap) {
                NowPlayingCard()
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                MasterCard()
                    .frame(width: metrics.homeMasterKnob + 64)
                    .frame(maxHeight: .infinity)
                PlayingAppsCard()
                    .frame(width: metrics.size == .compact ? 172 : 184)
                    .frame(maxHeight: .infinity)
            }
            NetworkCard()
        }
    }
}

// MARK: Now playing

private struct NowPlayingCard: View {
    @EnvironmentObject private var now: NowPlayingMonitor
    @EnvironmentObject private var mixer: AppVolumeMixer
    @EnvironmentObject private var prefs: DJPreferences
    @EnvironmentObject private var permissions: PermissionCenter
    @Environment(\.djTokens) private var tokens
    @Environment(\.panelMetrics) private var metrics
    @Environment(\.heroNamespace) private var hero

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let entry = now.entry {
                track(entry)
            } else if let row = mixer.rows.first(where: \.playing) {
                otherApp(row)
            } else {
                idle
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .djCard(padding: 10)
    }

    private func track(_ entry: NowPlaying) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top, spacing: 10) {
                ArtworkView(image: now.artwork, bundleID: entry.source.bundleID, size: metrics.homeArtwork)
                    .hero("artwork", hero)
                VStack(alignment: .leading, spacing: 4) {
                    SectionLabel(entry.source.appName)
                    Text(entry.title)
                        .djFont(.title)
                        .lineLimit(2)
                    Text(entry.artist)
                        .djFont(.body)
                        .foregroundStyle(tokens.secondary)
                        .lineLimit(1)
                    if !entry.album.isEmpty {
                        Text(entry.album)
                            .djFont(.caption)
                            .foregroundStyle(tokens.tertiary)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 0)
                    if entry.isPlaying {
                        LevelHistory(source: MeterSource(bank: mixer.meters, id: entry.source.bundleID),
                                     tint: tokens.accent, barWidth: 3)
                            .frame(height: 14)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .topLeading)
            }
            Spacer(minLength: 0)
            if entry.hasTimeline {
                Scrubber(entry: entry)
            }
            TransportButtons(size: 14)
                .frame(maxWidth: .infinity)
        }
    }

    /// An app that can't be scripted is playing. Media keys reach it when that's allowed.
    private func otherApp(_ row: AppVolumeRow) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top, spacing: 10) {
                ArtworkView(image: nil, bundleID: row.id, size: metrics.homeArtwork)
                    .hero("artwork", hero)
                VStack(alignment: .leading, spacing: 4) {
                    SectionLabel(String(localized: "Playing"))
                    Text(MixerDisplayName.short(bundleID: row.id, fallback: row.name))
                        .djFont(.title)
                        .lineLimit(2)
                    Spacer(minLength: 0)
                    LevelHistory(source: MeterSource(bank: mixer.meters, id: row.id), tint: tokens.accent)
                        .frame(height: 14)
                }
                .frame(maxWidth: .infinity, alignment: .topLeading)
            }
            Spacer(minLength: 0)
            if prefs.mediaKeys && permissions.accessibility {
                MediaKeyButtons()
                    .frame(maxWidth: .infinity)
            } else {
                Text("Turn on media keys in Settings › Extras to control this app.")
                    .djFont(.caption)
                    .foregroundStyle(tokens.tertiary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var idle: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top, spacing: 10) {
                ArtworkView(image: nil, bundleID: nil, size: metrics.homeArtwork)
                    .hero("artwork", hero)
                    .opacity(0.92)
                VStack(alignment: .leading, spacing: 6) {
                    SectionLabel(String(localized: "Now Playing"))
                    Text("Nothing is playing")
                        .djFont(.title)
                    Text("Start Music or Spotify, or any app with sound.")
                        .djFont(.body)
                        .foregroundStyle(tokens.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 0)
            HStack(spacing: 8) {
                ForEach(MediaSource.scriptable, id: \.bundleID) { source in
                    if source.isInstalled {
                        ChipButton(title: source.appName, systemImage: "play.fill") {
                            guard let url = source.appURL else { return }
                            NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
                        }
                    }
                }
            }
        }
    }
}

/// Play, next and previous as system media keys.
private struct MediaKeyButtons: View {
    @EnvironmentObject private var now: NowPlayingMonitor

    var body: some View {
        HStack(spacing: 18) {
            key("backward.fill", String(localized: "Previous"), .previous)
            key("playpause.fill", String(localized: "Play or Pause"), .toggle)
            key("forward.fill", String(localized: "Next"), .next)
        }
    }

    private func key(_ symbol: String, _ label: String, _ command: PlayerScripts.Command) -> some View {
        Button {
            now.sendMediaKey(command)
        } label: {
            Image(systemName: symbol)
                .font(.system(size: 17, weight: .semibold))
                .frame(width: 32, height: 30)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(label)
        .accessibilityLabel(label)
    }
}

// MARK: Master

private struct MasterCard: View {
    @EnvironmentObject private var mixer: AppVolumeMixer
    @Environment(\.djTokens) private var tokens
    @Environment(\.panelMetrics) private var metrics

    var body: some View {
        VStack(spacing: 6) {
            SectionLabel(String(localized: "Master"))
            DJKnob(value: level, label: String(localized: "Volume"), size: metrics.homeMasterKnob,
                   defaultValue: 0.5, bipolar: false, tint: tokens.accent,
                   format: { "\(Int(($0 * 100).rounded()))%" })
                .opacity(mixer.master.muted ? 0.45 : 1)
            HStack(spacing: 8) {
                Text(verbatim: "\(mixer.master.level)")
                    .djFont(.bigValue)
                    .foregroundStyle(mixer.master.muted ? tokens.tertiary : tokens.text)
                PadButton(title: "M", active: mixer.master.muted, tint: tokens.meterHot,
                          help: String(localized: "Mute")) {
                    mixer.toggleMasterMute()
                }
            }
            MeterBar(source: MeterSource(bank: mixer.meters, id: nil), axis: .horizontal, thickness: 4, stereo: true)
                .frame(width: metrics.homeMasterKnob)
            Spacer(minLength: 0)
            SystemOutputMenu()
                .frame(maxWidth: .infinity)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .djCard(padding: 10)
    }

    private var level: Binding<Double> {
        Binding(get: { Double(mixer.master.level) / 100 },
                set: { mixer.setMasterLevel(Int(($0 * 100).rounded())) })
    }
}

// MARK: Now on this Mac

private struct PlayingAppsCard: View {
    @EnvironmentObject private var model: DJModel
    @EnvironmentObject private var mixer: AppVolumeMixer
    @EnvironmentObject private var activity: ActivityCenter
    @Environment(\.djTokens) private var tokens

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionLabel(String(localized: "Now on this Mac"))
            if activity.sources.isEmpty {
                Text("Apps appear here while they make sound.")
                    .djFont(.caption)
                    .foregroundStyle(tokens.tertiary)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                VStack(spacing: 4) {
                    ForEach(activity.sources) { source in
                        ActivitySourceRow(source: source)
                    }
                }
            }
            Spacer(minLength: 0)
            HStack(spacing: 8) {
                ChipButton(title: PanelTab.mixer.title, systemImage: "slider.vertical.3") { model.select(.mixer) }
                ChipButton(title: PanelTab.dj.title, systemImage: "dial.medium") { model.select(.dj) }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .djCard(padding: 10)
    }
}

/// Icon, name, kind and mute. A click opens that strip in MIXER.
private struct ActivitySourceRow: View {
    let source: ActivitySource

    @EnvironmentObject private var model: DJModel
    @EnvironmentObject private var mixer: AppVolumeMixer
    @Environment(\.djTokens) private var tokens

    var body: some View {
        let row = mixer.rows.first { $0.id == source.bundleID }
        HStack(spacing: 8) {
            HStack(spacing: 8) {
                AppIconView(bundleID: source.bundleID, size: 20)
                VStack(alignment: .leading, spacing: 3) {
                    Text(MixerDisplayName.short(bundleID: source.bundleID, fallback: source.name))
                        .djFont(.caption)
                        .lineLimit(1)
                        .opacity(source.kind == .recent ? 0.7 : 1)
                    HStack(spacing: 4) {
                        Text(kindLabel)
                            .djFont(.label)
                            .foregroundStyle(tokens.tertiary)
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)
                        if source.kind == .playback {
                            MeterBar(source: MeterSource(bank: mixer.meters, id: source.bundleID),
                                     axis: .horizontal, thickness: 3)
                        }
                    }
                }
            }
            .contentShape(Rectangle())
            .onTapGesture { model.showStrip(source.bundleID) }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(verbatim: source.name))
            .accessibilityHint(Text("Shows this app in the mixer"))
            .accessibilityAddTraits(.isButton)
            if let row {
                PadButton(title: "M", active: row.muted, tint: tokens.meterHot, width: 24, height: 20,
                          help: String(localized: "Mute")) {
                    mixer.toggleMute(row.id)
                }
            }
        }
        .padding(.vertical, 2)
    }

    private var kindLabel: String {
        switch source.kind {
        case .playback: return String(localized: "Playing")
        case .microphone: return String(localized: "Microphone")
        case .recent: return String(localized: "Recent")
        }
    }
}

// MARK: Network

/// Speakers and Apple TVs found on the local network via Bonjour.
private struct NetworkCard: View {
    @EnvironmentObject private var network: NetworkDevices
    @Environment(\.djTokens) private var tokens
    @Environment(\.panelMetrics) private var metrics

    private var sortedDevices: [NetworkDevice] {
        network.devices.sorted { lhs, rhs in
            let left = (lhs.isAppleTV ? 2 : 0) + (lhs.playing?.isPlaying == true ? 1 : 0)
            let right = (rhs.isAppleTV ? 2 : 0) + (rhs.playing?.isPlaying == true ? 1 : 0)
            if left != right { return left > right }
            return lhs.name.localizedStandardCompare(rhs.name) == .orderedAscending
        }
    }

    var body: some View {
        let devices = sortedDevices
        let limit = metrics.size == .large ? 4 : 3
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                SectionLabel(String(localized: "ON THE NETWORK"))
                Spacer(minLength: 0)
                if !network.devices.isEmpty {
                    Text(verbatim: "\(network.devices.count)")
                        .djFont(.caption)
                        .foregroundStyle(tokens.tertiary)
                        .monospacedDigit()
                }
            }
            if network.devices.isEmpty {
                Text("Speakers and Apple TVs on your network show up here.")
                    .djFont(.caption)
                    .foregroundStyle(tokens.tertiary)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                HStack(spacing: 6) {
                    ForEach(devices.prefix(limit)) { device in
                        NetworkDeviceChip(device: device)
                            .frame(maxWidth: .infinity)
                    }
                    if devices.count > limit {
                        Menu {
                            ForEach(devices.dropFirst(limit)) { device in
                                if device.isAppleTV && network.pyatvAvailable {
                                    Button { network.playPause(device) } label: {
                                        Label(device.name, systemImage: device.playing?.isPlaying == true ? "pause.fill" : "play.fill")
                                    }
                                } else {
                                    Text(verbatim: "\(device.name) · \(device.kind.title)")
                                }
                            }
                        } label: {
                            Text(verbatim: "+\(devices.count - limit)")
                                .djFont(.caption)
                                .monospacedDigit()
                                .frame(minWidth: 28, minHeight: 28)
                        }
                        .menuStyle(.button)
                        .buttonStyle(.plain)
                        .menuIndicator(.hidden)
                        .fixedSize()
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .djCard(padding: 8)
    }
}

private struct NetworkDeviceChip: View {
    let device: NetworkDevice

    @EnvironmentObject private var network: NetworkDevices
    @Environment(\.djTokens) private var tokens

    private var subtitle: String {
        if let playing = device.playing, !playing.summary.isEmpty { return playing.summary }
        return device.kind.title
    }

    private var detail: String {
        if let playing = device.playing, !playing.summary.isEmpty { return playing.summary }
        guard device.isAppleTV else { return "" }
        return network.pyatvAvailable
            ? String(localized: "Waiting for now playing…")
            : String(localized: "For now playing: pipx install pyatv; atvremote wizard")
    }

    var body: some View {
        HStack(spacing: 6) {
            ZStack(alignment: .topTrailing) {
                Image(systemName: device.kind.symbol)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(tokens.secondary)
                    .frame(width: 24, height: 24)
                    .background(tokens.raised, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                Circle()
                    .fill(Color.green.opacity(0.9))
                    .frame(width: 7, height: 7)
                    .offset(x: 2, y: -2)
                    .accessibilityHidden(true)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: device.name)
                    .djFont(.caption)
                    .lineLimit(1)
                Text(verbatim: subtitle)
                    .djFont(.label)
                    .foregroundStyle(device.playing?.isPlaying == true ? tokens.secondary : tokens.tertiary)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if device.isAppleTV && network.pyatvAvailable {
                Button {
                    network.playPause(device)
                } label: {
                    Image(systemName: device.playing?.isPlaying == true ? "pause.fill" : "play.fill")
                        .font(.system(size: 11, weight: .semibold))
                        .frame(width: 24, height: 24)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(String(localized: "Play or Pause"))
                .accessibilityLabel(Text("Play or Pause"))
            }
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 6)
        .background(tokens.raised.opacity(0.55), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .accessibilityElement(children: .combine)
        .accessibilityLabel(Text(verbatim: "\(device.name), \(device.kind.title)"))
        .help(Text(verbatim: [device.name, device.kind.title, detail]
            .filter { !$0.isEmpty }.joined(separator: " · ")))
    }
}
