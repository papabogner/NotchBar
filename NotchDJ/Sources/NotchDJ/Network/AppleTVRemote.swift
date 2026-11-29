// Based on NotchBar (https://github.com/srisanthosh/NotchBar), GPLv3.
// Original copyright remains with the NotchBar authors. Notch DJ changes are under the same license.
import Foundation

/// Optional bridge to pyatv's `atvremote` for Apple TV now-playing and play/pause.
///
/// AirPlay-password TVs use a user-provided wrapper (`notchdj-atv`) that injects
/// `--airplay-password` / `--raop-password` from a file outside this app. Notch DJ never
/// reads or logs that password — it only launches the wrapper (or plain `atvremote`) by
/// absolute path. GUI apps do not have `~/.local/bin` on PATH.
enum AppleTVRemote {
    /// Cached absolute path of the bridge tool, or "" when missing.
    private static let lock = NSLock()
    nonisolated(unsafe) private static var cachedPath: String?
    nonisolated(unsafe) private static var checkedAt: Date = .distantPast
    /// Name (lowercased) → pyatv identifier from the last successful `scan`.
    nonisolated(unsafe) private static var scannedIDs: [String: String] = [:]

    /// Absolute path to `notchdj-atv` or `atvremote` when present, otherwise nil.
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

    /// Runs `scan` and remembers name → identifier. Call off the main actor.
    nonisolated static func refreshScan() {
        guard let path = toolPath else { return }
        guard let output = run(path, args: ["scan"]) else { return }
        let mapped = parseScan(output)
        lock.lock()
        for (name, id) in mapped { scannedIDs[name] = id }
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

    /// Prefer `--id` (Bonjour TXT, scan cache, or name). Never rely on PATH.
    private nonisolated static func targetArgs(name: String, id: String?) -> [String] {
        if let id, !id.isEmpty { return ["--id", id] }
        lock.lock()
        let scanned = scannedIDs[name.lowercased()]
        lock.unlock()
        if let scanned, !scanned.isEmpty { return ["--id", scanned] }
        return ["--name", name]
    }

    private nonisolated static func locate() -> String? {
        // Expand home ourselves: GUI apps often lack ~/.local/bin on PATH.
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        // Prefer the AirPlay-password wrapper when Philipp installed it.
        let candidates = [
            "\(home)/.local/bin/notchdj-atv",
            "\(home)/.local/bin/atvremote",
            "/opt/homebrew/bin/atvremote",
            "/usr/local/bin/atvremote",
        ]
        let file = FileManager.default
        for path in candidates where file.isExecutableFile(atPath: path) {
            return path
        }
        return nil
    }

    /// Runs the bridge with a hard timeout. Returns stdout on exit 0, otherwise nil.
    /// Does not read stderr into logs — the wrapper may echo auth noise we must not keep.
    private nonisolated static func run(_ path: String, args: [String]) -> String? {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: path)
        process.arguments = args
        var environment = ProcessInfo.processInfo.environment
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        environment["HOME"] = home
        process.environment = environment
        process.currentDirectoryURL = URL(fileURLWithPath: home)
        let stdout = Pipe()
        // Discard stderr so AirPlay auth chatter is never retained.
        process.standardOutput = stdout
        process.standardError = FileHandle.nullDevice
        process.standardInput = FileHandle.nullDevice
        do {
            try process.run()
        } catch {
            return nil
        }
        let timeout: TimeInterval = args.contains("scan") ? 12 : 5
        let deadline = Date().addingTimeInterval(timeout)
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

    /// Parses `scan` blocks into lowercased name → identifier.
    nonisolated static func parseScan(_ text: String) -> [String: String] {
        var result: [String: String] = [:]
        var name: String?
        var identifier: String?
        func flush() {
            if let name, let identifier, !name.isEmpty, !identifier.isEmpty {
                result[name.lowercased()] = identifier
            }
            name = nil
            identifier = nil
        }
        for raw in text.split(whereSeparator: \.isNewline) {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.isEmpty || line.hasPrefix("=") || line.hasPrefix("-") {
                flush()
                continue
            }
            guard let colon = line.firstIndex(of: ":") else { continue }
            let key = line[..<colon].trimmingCharacters(in: .whitespaces).lowercased()
            let value = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
            if key == "name" {
                if name != nil { flush() }
                name = value
            } else if key == "identifier" || key == "id" {
                identifier = value
            }
        }
        flush()
        return result
    }

    /// Parses pyatv's `playing` dump. Unknown or missing lines are ignored.
    ///
    /// Typical lines: Media type, Device state (Idle/Playing/Paused), Title, Artist, Album,
    /// Position, App (`Name (bundle.id)`).
    nonisolated static func parsePlaying(_ text: String) -> AppleTVPlaying? {
        var fields: [String: String] = [:]
        for raw in text.split(whereSeparator: \.isNewline) {
            let line = raw.trimmingCharacters(in: .whitespaces)
            guard !line.isEmpty else { continue }
            guard let colon = line.firstIndex(of: ":") else { continue }
            let key = line[..<colon].trimmingCharacters(in: .whitespaces).lowercased()
            let value = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
            if key.isEmpty { continue }
            fields[key] = value
        }
        let state = (fields["device state"] ?? fields["state"] ?? "").lowercased()
        let title = fields["title"] ?? ""
        let artist = fields["artist"] ?? ""
        let app = Self.displayApp(fields["app"] ?? "")
        let media = fields["media type"] ?? ""
        // Match "playing" only — "paused" and "idle" must not count as playing.
        let isPlaying = state == "playing" || state.hasPrefix("playing ")
        let appOrMedia = app.isEmpty ? media : app
        if title.isEmpty && artist.isEmpty && appOrMedia.isEmpty && !isPlaying {
            // Idle with nothing to show.
            if state.contains("idle") || state.contains("pause") { return nil }
            return nil
        }
        return AppleTVPlaying(title: title, artist: artist, app: appOrMedia, isPlaying: isPlaying)
    }

    /// `TV (com.apple.TVWatchList)` → `TV`. Bare names stay as-is.
    private nonisolated static func displayApp(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespaces)
        guard let open = trimmed.lastIndex(of: "("), open > trimmed.startIndex else { return trimmed }
        return trimmed[..<open].trimmingCharacters(in: .whitespaces)
    }
}
