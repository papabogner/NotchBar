// Based on NotchBar (https://github.com/srisanthosh/NotchBar), GPLv3.
// Original copyright remains with the NotchBar authors. Notch DJ changes are under the same license.
import Foundation

/// Optional bridge to `atvremote` from pyatv. Used only for Apple TV now-playing and play/pause.
///
/// Pairing and the Companion/MRP protocol stay outside Notch DJ. When pyatv is not installed,
/// the UI shows a short install hint instead.
///
/// Always launched by absolute path: GUI apps do not have `~/.local/bin` on PATH. Credentials
/// come from pyatv's default storage (`~/.pyatv.conf`); HOME is set explicitly on the process.
enum AppleTVRemote {
    /// Cached absolute path of `atvremote`, or "" when missing.
    private static let lock = NSLock()
    nonisolated(unsafe) private static var cachedPath: String?
    nonisolated(unsafe) private static var checkedAt: Date = .distantPast
    /// Name (lowercased) → pyatv identifier from the last successful `atvremote scan`.
    nonisolated(unsafe) private static var scannedIDs: [String: String] = [:]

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

    /// Runs `atvremote scan` and remembers name → identifier. Call off the main actor.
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
        let candidates = [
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

    /// Runs `atvremote` with a hard timeout. Returns stdout on exit 0, otherwise nil.
    private nonisolated static func run(_ path: String, args: [String]) -> String? {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: path)
        process.arguments = args
        // pyatv stores pairings in ~/.pyatv.conf; GUI launches may lack a usable HOME.
        var environment = ProcessInfo.processInfo.environment
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        environment["HOME"] = home
        // Keep PATH empty of reliance: the executable is already absolute.
        process.environment = environment
        process.currentDirectoryURL = URL(fileURLWithPath: home)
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
        // Scan can be slower than playing; allow a bit more time for scan.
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

    /// Parses `atvremote scan` blocks into lowercased name → identifier.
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
        let title = fields["title"] ?? ""
        let artist = fields["artist"] ?? ""
        let app = fields["app"] ?? fields["media type"] ?? ""
        // Match "playing", not "paused" (which also contains "play").
        let isPlaying = state.contains("playing")
        if title.isEmpty && artist.isEmpty && app.isEmpty && !isPlaying { return nil }
        return AppleTVPlaying(title: title, artist: artist, app: app, isPlaying: isPlaying)
    }
}
