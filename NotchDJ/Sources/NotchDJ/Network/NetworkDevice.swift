// Based on NotchBar (https://github.com/srisanthosh/NotchBar), GPLv3.
// Original copyright remains with the NotchBar authors. Notch DJ changes are under the same license.
import Foundation

/// A speaker, Apple TV or cast target found on the local network.
struct NetworkDevice: Identifiable, Equatable, Sendable {
    enum Kind: String, Sendable {
        case appleTV, homePod, airPlay, chromecast, sonos

        var title: String {
            switch self {
            case .appleTV: return String(localized: "Apple TV")
            case .homePod: return String(localized: "HomePod")
            case .airPlay: return String(localized: "AirPlay")
            case .chromecast: return String(localized: "Chromecast")
            case .sonos: return String(localized: "Sonos")
            }
        }

        var symbol: String {
            switch self {
            case .appleTV: return "appletv.fill"
            case .homePod: return "homepod.fill"
            case .airPlay: return "airplayaudio"
            case .chromecast: return "tv.fill"
            case .sonos: return "hifispeaker.fill"
            }
        }

        /// Higher wins when the same name advertises several Bonjour types.
        var rank: Int {
            switch self {
            case .appleTV: return 5
            case .homePod: return 4
            case .sonos: return 3
            case .chromecast: return 2
            case .airPlay: return 1
            }
        }
    }

    /// Stable key: lowercased display name.
    var id: String { name.lowercased() }
    var name: String
    var kind: Kind
    /// Bonjour service types currently advertising this name, such as `_airplay._tcp`.
    var serviceTypes: Set<String>
    /// pyatv identifier from a TXT record, when one was published.
    var remoteID: String?
    var playing: AppleTVPlaying?

    var isAppleTV: Bool { kind == .appleTV }
}

/// What an Apple TV reports through `atvremote playing`, when pyatv is installed.
struct AppleTVPlaying: Equatable, Sendable {
    var title: String
    var artist: String
    var app: String
    var isPlaying: Bool

    var summary: String {
        let head = [title, artist].filter { !$0.isEmpty }.joined(separator: " · ")
        if head.isEmpty { return app }
        if app.isEmpty { return head }
        return "\(head) · \(app)"
    }
}
