// Based on NotchBar (https://github.com/srisanthosh/NotchBar), GPLv3.
// Original copyright remains with the NotchBar authors. Notch DJ changes are under the same license.
import Foundation

/// Local-network speakers for the HOME card. Bonjour runs only while the panel is open;
/// Apple TV now-playing via pyatv is polled every 5 seconds in that same window.
@MainActor
final class NetworkDevices: ObservableObject {
    @Published private(set) var devices: [NetworkDevice] = []
    @Published private(set) var pyatvAvailable = false

    private let browser = NetworkBrowser()
    private var panelVisible = false
    private var pollTask: Task<Void, Never>?
    private var scannedOnce = false
    private var isPreview = false

    init(preview: [NetworkDevice]? = nil) {
        if let preview {
            isPreview = true
            devices = preview
            pyatvAvailable = preview.contains { $0.playing != nil }
            return
        }
        let store = self
        browser.onChange = { store.publishBrowser() }
        pyatvAvailable = AppleTVRemote.isAvailable
    }

    /// Panel opened or closed. Discovery and the Apple TV poll follow this.
    func setPanelVisible(_ visible: Bool) {
        guard !isPreview, visible != panelVisible else { return }
        panelVisible = visible
        if visible {
            AppleTVRemote.refreshAvailability()
            pyatvAvailable = AppleTVRemote.isAvailable
            scannedOnce = false
            browser.start()
            publishBrowser()
            startPolling()
        } else {
            stopPolling()
            browser.stop()
            // Keep the last list so the card does not flash empty on a quick reopen.
        }
    }

    func playPause(_ device: NetworkDevice) {
        guard !isPreview, device.isAppleTV else { return }
        let name = device.name
        let id = resolvedID(for: device)
        Task.detached(priority: .userInitiated) {
            _ = AppleTVRemote.playPause(name: name, id: id)
            try? await Task.sleep(for: .milliseconds(400))
            let playing = AppleTVRemote.playing(name: name, id: id)
            await MainActor.run { [weak self] in
                self?.applyPlaying(name: name, playing: playing)
            }
        }
    }

    private func publishBrowser() {
        let next = browser.devices()
        let previous = Dictionary(uniqueKeysWithValues: devices.map { ($0.id, $0.playing) })
        devices = next.map { device in
            var copy = device
            copy.playing = previous[device.id] ?? device.playing
            return copy
        }
        if panelVisible { ensurePolling() }
    }

    private func startPolling() {
        stopPolling()
        guard pyatvAvailable else { return }
        let store = self
        pollTask = Task { @MainActor in
            while !Task.isCancelled, store.panelVisible {
                await store.refreshAppleTVs()
                try? await Task.sleep(for: .seconds(5), tolerance: .seconds(0.5))
            }
        }
    }

    private func ensurePolling() {
        guard panelVisible, pyatvAvailable else {
            stopPolling()
            return
        }
        if pollTask == nil { startPolling() }
    }

    private func stopPolling() {
        pollTask?.cancel()
        pollTask = nil
    }

    private func refreshAppleTVs() async {
        if !scannedOnce {
            scannedOnce = true
            await Task.detached(priority: .utility) {
                AppleTVRemote.refreshScan()
            }.value
        }
        let targets = devices.filter(\.isAppleTV)
        guard !targets.isEmpty else { return }
        for device in targets {
            if Task.isCancelled || !panelVisible { return }
            let name = device.name
            let id = resolvedID(for: device)
            let playing = await Task.detached(priority: .utility) {
                AppleTVRemote.playing(name: name, id: id)
            }.value
            applyPlaying(name: name, playing: playing)
        }
    }

    private func resolvedID(for device: NetworkDevice) -> String? {
        if let id = device.remoteID, !id.isEmpty { return id }
        return nil // AppleTVRemote falls back to its scan cache, then --name.
    }

    private func applyPlaying(name: String, playing: AppleTVPlaying?) {
        guard let index = devices.firstIndex(where: { $0.name == name }) else { return }
        if devices[index].playing != playing {
            devices[index].playing = playing
        }
    }
}
