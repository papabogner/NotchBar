// Based on NotchBar (https://github.com/srisanthosh/NotchBar), GPLv3.
// Original copyright remains with the NotchBar authors. Notch DJ changes are under the same license.
import Foundation
import Network

/// Bonjour discovery for speakers and Apple TVs on the local network.
///
/// Starts only while the panel is open. Results are coalesced onto the main actor; nothing
/// polls. macOS may ask for Local Network the first time a browser starts.
@MainActor
final class NetworkBrowser {
    /// Service type without the trailing domain, as NWBrowser expects.
    private static let types = [
        "_airplay._tcp",
        "_raop._tcp",
        "_companion-link._tcp",
        "_mediaremotetv._tcp",
        "_googlecast._tcp",
        "_sonos._tcp",
        "_spotify-connect._tcp",
    ]

    private struct Session {
        var type: String
        var browser: NWBrowser
    }

    private var sessions: [Session] = []
    /// Raw sightings keyed by "name|type".
    private var sightings: [String: Sighting] = [:]
    private var publishWork: DispatchWorkItem?
    var onChange: (@MainActor () -> Void)?

    private struct Sighting: Equatable {
        var name: String
        var type: String
        var remoteID: String?
    }

    var isRunning: Bool { !sessions.isEmpty }

    func start() {
        guard sessions.isEmpty else { return }
        for type in Self.types {
            let descriptor = NWBrowser.Descriptor.bonjour(type: type, domain: nil)
            let browser = NWBrowser(for: descriptor, using: .tcp)
            let owner = self
            let serviceType = type
            browser.stateUpdateHandler = { state in
                if case .failed = state {
                    DispatchQueue.main.async {
                        MainActor.assumeIsolated { owner.schedulePublish() }
                    }
                }
            }
            browser.browseResultsChangedHandler = { results, _ in
                DispatchQueue.main.async {
                    MainActor.assumeIsolated { owner.ingest(type: serviceType, results: results) }
                }
            }
            browser.start(queue: .main)
            sessions.append(Session(type: type, browser: browser))
        }
    }

    func stop() {
        publishWork?.cancel()
        publishWork = nil
        sessions.forEach { $0.browser.cancel() }
        sessions = []
        // Leave sightings in place so the HOME card can keep the last list while closed.
    }

    /// Grouped devices from the current Bonjour results.
    func devices() -> [NetworkDevice] {
        var byName: [String: NetworkDevice] = [:]
        for sighting in sightings.values {
            let key = sighting.name.lowercased()
            let kind = Self.kind(for: sighting.type, name: sighting.name)
            if var existing = byName[key] {
                existing.serviceTypes.insert(sighting.type)
                if kind.rank > existing.kind.rank { existing.kind = kind }
                if existing.remoteID == nil { existing.remoteID = sighting.remoteID }
                byName[key] = existing
            } else {
                byName[key] = NetworkDevice(name: sighting.name, kind: kind,
                                            serviceTypes: [sighting.type], remoteID: sighting.remoteID)
            }
        }
        return byName.values.sorted {
            if $0.kind.rank != $1.kind.rank { return $0.kind.rank > $1.kind.rank }
            return $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
        }
    }

    private func ingest(type: String, results: Set<NWBrowser.Result>) {
        sightings = sightings.filter { $0.value.type != type }
        for result in results {
            guard case let .service(name, serviceType, _, _) = result.endpoint else { continue }
            let trimmed = Self.displayName(name)
            guard !trimmed.isEmpty else { continue }
            let remoteID = Self.remoteID(from: result.metadata)
            let resolvedType = serviceType.isEmpty ? type : serviceType
            sightings["\(trimmed.lowercased())|\(resolvedType)"] =
                Sighting(name: trimmed, type: resolvedType, remoteID: remoteID)
        }
        schedulePublish()
    }

    private func schedulePublish() {
        publishWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated { self?.onChange?() }
        }
        publishWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2, execute: work)
    }

    /// RAOP publishes `AABBCCDDEEFF@Living Room`. Keep the part after @ for grouping.
    private static func displayName(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if let at = trimmed.firstIndex(of: "@") {
            let after = trimmed[trimmed.index(after: at)...].trimmingCharacters(in: .whitespacesAndNewlines)
            if !after.isEmpty { return String(after) }
        }
        return trimmed
    }

    private static func kind(for type: String, name: String) -> NetworkDevice.Kind {
        let lower = name.lowercased()
        if type == "_mediaremotetv._tcp" { return .appleTV }
        if type == "_googlecast._tcp" { return .chromecast }
        if type == "_sonos._tcp" { return .sonos }
        if type == "_spotify-connect._tcp" {
            return lower.contains("sonos") ? .sonos : .airPlay
        }
        if lower.contains("homepod") { return .homePod }
        // "Wohnzimmer TV", "Apple TV", "Bedroom Apple TV", …
        if lower.contains("apple tv") || lower.contains("appletv") || lower.hasSuffix(" tv") {
            return .appleTV
        }
        // Companion Link is shared by Apple TV, HomePod and some Macs. Prefer Apple TV only
        // when the name already says so; otherwise treat it as AirPlay until mediaremotetv appears.
        if type == "_companion-link._tcp" {
            if lower.contains("tv") { return .appleTV }
            if lower.contains("homepod") { return .homePod }
            return .airPlay
        }
        return .airPlay
    }

    private static func remoteID(from metadata: NWBrowser.Result.Metadata) -> String? {
        guard case let .bonjour(txt) = metadata else { return nil }
        // pyatv and Apple devices publish several identifier keys across service types.
        for key in ["Unique Identifier", "uniqueid", "deviceid", "di", "id", "si"] {
            if let value = txt[key], !value.isEmpty {
                // Strip separators so values match pyatv identifiers like DEC1A54C2EB3.
                let compact = value.replacingOccurrences(of: ":", with: "")
                    .replacingOccurrences(of: "-", with: "")
                return compact.isEmpty ? value : compact
            }
        }
        return nil
    }
}
