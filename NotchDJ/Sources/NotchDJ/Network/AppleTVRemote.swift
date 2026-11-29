// Based on NotchBar (https://github.com/srisanthosh/NotchBar), GPLv3.
// Original copyright remains with the NotchBar authors. Notch DJ changes are under the same license.
import Foundation

/// Optional bridge to `atvremote` from pyatv. Used only for Apple TV now-playing and play/pause.
///
/// Pairing and the Companion/MRP protocol stay outside Notch DJ. When pyatv is not installed,
/// the UI shows a short install hint instead.
enum AppleTVRemote {
    /// Cached path of `atvremote`, or "" when missing. Re-checked after a miss every few minutes.
    private static let lock = NSLock()
    nonisolated(unsafe) private static var cachedPath: String?
    nonisolated(unsafe) private static var checkedAt: Date = .distantPast

    /// Absolute path to `atvremote` when it is on disk, otherwise nil.
    static var toolPath: String? {
        lock.lock()
        defer { lock.unlock() }
        if let cachedPath, !cachedPath.isEmpty { return cachedPath }
        if cachedPath == "", Date().timeIntervalSince(checkedAt) < 120 { return nil }
        let found = locate()
        cachedPath = found ?? ""
        checkedAt = Date()
        return found
    }

    static var isAvailable: Bool { toolPath != nil }

    /// Clears the path cache so the next call looks again, for example after an install.
    static func refreshAvailability() {
        lock.lock()
        cachedPath = nil
        checkedAt = .distantPast
        lock.unlock()
    }

    /// Reads now-playing. Call off the main actor: it waits on a short-lived process.
    nonisolated static func playing(name: String, id: String?) -> AppleTVPlaying? {
        guard let path = toolPath else { return nil }
        var args = targetArgs(name: name, id: id)
        args.append("playing")
        guard let output = run(path, args: args) else { return nil }
        return parsePlaying(output)
    }

    /// Toggles play/pause on the named Apple TV. Call off the main actor.
    @discardableResult
    nonisolated static func playPause(name: String, id: String?) -> Bool {
        guard let path = toolPath else { return false }
        var args = targetArgs(name: name, id: id)
        args.append("play_pause")
        return run(path, args: args) != nil
    }

    private nonisolated static func targetArgs(name: String, id: String?) -> [String] {
        if let id, !id.isEmpty { return ["--id", id] }
        return ["--name", name]
    }

    private nonisolated static func locate() -> String? {
        let home = NSHomeDirectory()
        let candidates = [
            "/opt/homebrew/bin/atvremote",
            "/usr/local/bin/atvremote",
            "\(home)/.local/bin/atvremote",
        ]
        let file = FileManager.default
        for path in candidates where file.isExecutableFile(atPath: path) {
            return path
        }
        return nil
    }

    /// Runs `atvremote` with a hard timeout. Returns stdout on exit 0, otherwise nil.
    private nonisolated static func run(_ path: String, args: [String]) -> String? {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: path)
        process.arguments = args
        let stdout = Pipe()
        let stderr = Pipe()
        process.standardOutput = stdout
        process.standardError = stderr
        process.standardInput = FileHandle.nullDevice
        do {
            try process.run()
        } catch {
            return nil
        }
        // atvremote should answer quickly; hang protection for a missing or unpaired device.
        let deadline = Date().addingTimeInterval(4)
        while process.isRunning, Date() < deadline {
            Thread.sleep(forTimeInterval: 0.05)
        }
        if process.isRunning {
            process.terminate()
            process.waitUntilExit()
            return nil
        }
        guard process.terminationStatus == 0 else { return nil }
        let data = stdout.fileHandleForReading.readDataToEndOfFile()
        return String(data: data, encoding: .utf8)
    }

    /// Parses the key/value dump from `atvremote playing`.
    nonisolated static func parsePlaying(_ text: String) -> AppleTVPlaying? {
        var fields: [String: String] = [:]
        for raw in text.split(whereSeparator: \.isNewline) {
            let line = raw.trimmingCharacters(in: .whitespaces)
            guard let colon = line.firstIndex(of: ":") else { continue }
            let key = line[..<colon].trimmingCharacters(in: .whitespaces).lowercased()
            let value = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
            fields[key] = value
        }
        let state = (fields["device state"] ?? fields["state"] ?? "").lowercased()
        // Idle with no title is not useful on the card.
        let title = fields["title"] ?? ""
        let artist = fields["artist"] ?? ""
        let app = fields["app"] ?? fields["media type"] ?? ""
        // Match "playing", not "paused" (which also contains "play").
        let isPlaying = state.contains("playing")
        if title.isEmpty && artist.isEmpty && app.isEmpty && !isPlaying { return nil }
        return AppleTVPlaying(title: title, artist: artist, app: app, isPlaying: isPlaying)
    }
}
