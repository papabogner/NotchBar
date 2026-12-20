import AppKit
import Combine

/// macOS alert volume is separate from master output and from application process taps.
/// Standard Additions defines this as an integer percentage (0...100) of output volume.
@MainActor
final class SystemSounds: ObservableObject {
    @Published private(set) var level: Int?
    @Published private(set) var error: String?

    private let isPreview: Bool
    private var confirmedLevel: Int?
    private var restoreLevel = 50
    private var pendingLevel: Int?
    private var wantsRefresh = false
    private var revision = 0
    private var worker: Task<Void, Never>?

    init(preview: Bool = false) {
        isPreview = preview
        if preview {
            level = 50
            confirmedLevel = 50
        }
    }

    func refresh() {
        guard !isPreview else { return }
        wantsRefresh = true
        startWorker()
    }

    func setLevel(_ value: Int) {
        guard level != nil else { return }
        let value = min(100, max(0, value))
        if value > 0 { restoreLevel = value }
        level = value
        error = nil
        guard !isPreview else { return }
        revision += 1
        pendingLevel = value
        startWorker()
    }

    func toggleMute() {
        guard let level else { return }
        if level > 0 { restoreLevel = level }
        setLevel(level == 0 ? restoreLevel : 0)
    }

    /// One worker coalesces fader drags and serializes writes, so an earlier command can
    /// never finish after a later command and put the system back at the wrong volume.
    private func startWorker() {
        guard worker == nil else { return }
        worker = Task { [weak self] in
            guard let self else { return }
            while pendingLevel != nil || wantsRefresh {
                if pendingLevel != nil {
                    try? await Task.sleep(for: .milliseconds(60))
                }
                let target = pendingLevel
                pendingLevel = nil
                wantsRefresh = false
                let currentRevision = revision
                let reading = await Task.detached(priority: .userInitiated) {
                    SystemSoundScript.perform(level: target)
                }.value
                guard currentRevision == revision else { continue }
                if let actual = reading.level {
                    confirmedLevel = actual
                    level = actual
                    if actual > 0 { restoreLevel = actual }
                    error = nil
                } else {
                    level = confirmedLevel
                    error = reading.error
                }
            }
            worker = nil
        }
    }
}

/// Uses only Standard Additions, without sending Apple Events to another application.
enum SystemSoundScript {
    struct Reading: Sendable {
        var level: Int?
        var error: String?
    }

    static func source(level: Int?) -> String {
        let write = level.map { "set volume alert volume \(min(100, max(0, $0)))\n" } ?? ""
        return "with timeout of 3 seconds\n\(write)return alert volume of (get volume settings)\nend timeout"
    }

    static func perform(level: Int?) -> Reading {
        // osascript provides a registered scripting host even when Notch DJ runs as a
        // menu-bar app or this path is exercised by a command-line regression harness.
        let process = Process()
        let output = Pipe()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        process.arguments = ["-e", source(level: level)]
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        do { try process.run() } catch {
            return Reading(error: String(localized: "Systemtöne konnten nicht gelesen oder geändert werden. Erneut versuchen."))
        }
        let data = output.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        let text = String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        guard process.terminationStatus == 0, let actual = Int(text), (0...100).contains(actual) else {
            return Reading(error: String(localized: "Systemtöne konnten nicht gelesen oder geändert werden. Erneut versuchen."))
        }
        return Reading(level: actual)
    }
}
