import AppKit
import SwiftUI

/// Native views and simulated data only; never launches players, taps, or changes alert volume.
@main @MainActor
struct DJQA {
    static func main() throws {
        NSApplication.shared.setActivationPolicy(.accessory)
        let directory = URL(fileURLWithPath: CommandLine.arguments[1])
        let music = NowPlaying(source: .music, trackID: "qa-music", title: "Deck B distinct title",
                               artist: "Second artist", isPlaying: true)
        let cover = NSImage(size: NSSize(width: 8, height: 8))
        let now = NowPlayingMonitor(preview: PreviewData.track, artwork: cover, additionalPreviews: [music])
        precondition(now.entry(for: "com.spotify.client")?.title == "Midnight City")
        precondition(now.entry(for: "com.apple.Music")?.artist == "Second artist")
        precondition(now.entry(for: "com.apple.Safari") == nil)
        precondition(now.artwork(for: "com.spotify.client") === cover)
        precondition(now.artwork(for: "com.apple.Music") == nil, "Never borrow another app's cover")
        now.togglePlay(bundleID: "com.apple.Music")
        precondition(now.entry(for: "com.apple.Music")?.isPlaying == false)
        precondition(now.entry?.isPlaying == true, "Deck B transport must not pause deck A")
        now.togglePlay(bundleID: "com.spotify.client")
        precondition(now.entry?.isPlaying == false)
        print("PASS: separate player metadata, cover fallback and scoped transport")
        precondition(TemplateID.allCases.count == 7)
        for id in TemplateID.allCases {
            for size in PanelSize.allCases {
                try render(id: id, size: size, tab: .dj, directory: directory)
            }
        }
        try render(id: .studio, size: .compact, tab: .mixer, directory: directory)
        try render(id: .teenage, size: .regular, tab: .mixer, directory: directory)
        try render(id: .classic, size: .compact, tab: .dj, directory: directory, empty: true)
        print("PASS: rendered all 7 templates at all 3 sizes, mixer and empty decks")
    }

    static func render(id: TemplateID, size: PanelSize, tab: PanelTab, directory: URL, empty: Bool = false) throws {
        let stage = PreviewStage()
        stage.prefs.template = id
        stage.prefs.panelSize = size
        let music = NowPlaying(source: .music, trackID: "qa-music", title: "A different song on deck B",
                               artist: "Second artist", isPlaying: true)
        let now = NowPlayingMonitor(preview: PreviewData.track, additionalPreviews: [music])
        if empty {
            stage.mixer.assign(.a, nil)
            stage.mixer.assign(.b, nil)
        } else {
            stage.mixer.assign(.a, "com.spotify.client")
            stage.mixer.assign(.b, "com.apple.Music")
        }
        let model = DJModel(mixer: stage.mixer, now: now, prefs: stage.prefs, permissions: stage.permissions,
                            network: stage.network, preview: true)
        model.screenSize = CGSize(width: 1280, height: 800)
        model.open(tab)
        let root = PanelRootView(model: model, prefs: stage.prefs)
            .environmentObject(model).environmentObject(stage.mixer).environmentObject(now)
            .environmentObject(stage.prefs).environmentObject(stage.permissions)
            .environmentObject(stage.network).environmentObject(model.activity)
        let host = NSHostingView(rootView: root)
        host.sizingOptions = []
        let frame = NSRect(origin: .zero, size: DJWindow.canvas)
        host.frame = frame
        let window = NSWindow(contentRect: frame, styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.backgroundColor = .systemPink
        window.contentView = host
        window.orderFrontRegardless()
        RunLoop.main.run(until: Date().addingTimeInterval(0.25))
        host.layoutSubtreeIfNeeded()
        let bitmap = host.bitmapImageRepForCachingDisplay(in: host.bounds)!
        host.cacheDisplay(in: host.bounds, to: bitmap)
        let name = "\(id.rawValue)-\(size.rawValue)-\(tab.rawValue)\(empty ? "-empty" : "")"
        try bitmap.representation(using: .png, properties: [:])!.write(to: directory.appendingPathComponent(name + ".png"))
        print("rendered \(name): \(model.metrics.width) × \(model.metrics.height)")
        window.close()
    }
}
