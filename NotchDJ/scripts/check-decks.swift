// Appended to AppVolumeMixer.swift by check-decks.py, to exercise production internals
// without changing their visibility or starting any Core Audio taps.
import Foundation

@main
private enum DeckRegressionChecks {
    @MainActor
    static func main() {
        AppVolumeMixer.checkDeckAssignment()
        if #available(macOS 14.4, *) { MixerEngine.checkGainComposition() }
        print("PASS: automatic/recent decks, explicit choices, swaps, equal-power gains, live tone mapping")
    }
}

extension AppVolumeMixer {
    @MainActor
    fileprivate static func checkDeckAssignment() {
        let music = "com.apple.Music"
        let spotify = "com.spotify.client"
        let vlc = "org.videolan.vlc"
        let quickLook = "com.apple.finder.quicklook"
        let mixer = AppVolumeMixer(preview: [])
        func setRows(_ players: [(String, Bool)]) {
            mixer.rows = players.map { AppVolumeRow(id: $0.0, name: $0.0, level: 100, muted: false, playing: $0.1) }
            mixer.assignDefaultCrossPairIfNeeded()
        }
        setRows([(music, false), (spotify, false)])
        precondition(mixer.crossA == nil && mixer.crossB == nil, "Idle, never-played apps should not auto-load")
        mixer.setPreferredDeckApp(music)
        setRows([(spotify, true), (music, true)])
        precondition(mixer.crossA == music && mixer.crossB == spotify, "Two current players fill both decks")
        setRows([(music, false), (spotify, true)])
        precondition(mixer.crossA == music && mixer.crossB == spotify, "Pausing retains a recently playing deck")
        setRows([(music, false), (spotify, true), (vlc, true)])
        precondition(mixer.crossA == vlc && mixer.crossB == spotify, "New active player replaces older paused player, retaining the other side")
        setRows([(music, false), (spotify, false), (vlc, false)])
        precondition(Set([mixer.crossA, mixer.crossB].compactMap { $0 }) == Set([spotify, vlc]), "Latest paused pair remains loaded")

        mixer.assign(.a, music)
        setRows([(music, false), (spotify, true), (vlc, true)])
        precondition(mixer.crossA == music && !mixer.usesAutomaticDecks, "Manual source remains pinned during other playback")
        mixer.assign(.b, nil)
        setRows([(music, false), (spotify, true), (vlc, true), (quickLook, true)])
        precondition(mixer.crossB == nil, "Explicit Empty remains empty")
        mixer.useAutomaticDecks()
        precondition(mixer.usesAutomaticDecks && [mixer.crossA, mixer.crossB].contains(quickLook), "Automatic mode restores newest helper player")
        precondition(mixer.crossA != mixer.crossB, "Automatic assignment cannot duplicate a source")

        let beforeA = mixer.crossA
        let beforeB = mixer.crossB
        mixer.assign(.a, beforeB)
        precondition(mixer.crossA == beforeB && mixer.crossB == beforeA, "Choosing the occupied app swaps atomically")
        mixer.swapDecks()
        precondition(mixer.crossA == beforeA && mixer.crossB == beforeB, "Explicit swap restores the pair")
        let survivor = mixer.crossB!
        setRows([(music, false), (survivor, true)])
        precondition(mixer.crossA == music && mixer.crossB == survivor, "Exited manual source falls back while surviving manual source stays")

        mixer.toneA = DeckTone(hi: 0.8, mid: 0.3, low: 0.1, filter: 0.2, gain: 0.7)
        mixer.toneB = DeckTone(hi: 0.1, mid: 0.7, low: 0.8, filter: 0.8, gain: 0.4)
        precondition(mixer.toneMap()[mixer.crossA!] == mixer.toneA && mixer.toneMap()[mixer.crossB!] == mixer.toneB)
        mixer.swapDecks()
        precondition(mixer.toneMap()[mixer.crossA!] == mixer.toneA && mixer.toneMap()[mixer.crossB!] == mixer.toneB,
                     "Swapping apps remaps the physical deck's live EQ/filter")

        mixer.crossCurve = .smooth
        mixer.crossfadeEngaged = true
        for index in 0...100 {
            mixer.crossfade = Double(index) / 100
            let gains = mixer.crossGains
            let a = gains[mixer.crossA!]!
            let b = gains[mixer.crossB!]!
            precondition(a >= 0 && b >= 0 && abs(a * a + b * b - 1) < 0.00001,
                         "Equal-power curve maintains constant summed power across the complete travel")
        }
        mixer.crossfade = 0
        precondition(mixer.crossGains[mixer.crossA!] == 1 && mixer.crossGains[mixer.crossB!] == 0)
        mixer.crossfade = 1
        precondition(mixer.crossGains[mixer.crossA!]! < 0.000001 && mixer.crossGains[mixer.crossB!] == 1)

        mixer.useAutomaticDecks()
        setRows([(music, false), (survivor, false), (quickLook, true)])
        precondition([mixer.crossA, mixer.crossB].contains(quickLook), "Moving the crossfader must not disable later automatic assignment")
        print("PASS: deck assignment and crossfade regression scenarios")
    }
}

@available(macOS 14.4, *)
extension MixerEngine {
    fileprivate static func checkGainComposition() {
        let mixer = MainActor.assumeIsolated { AppVolumeMixer(preview: []) }
        let engine = MixerEngine(mixer: mixer)
        let id = "com.spotify.client"
        let center = Float(sqrt(0.5))
        let gain = engine.gainValue(id: id, level: Level(level: 80, muted: false), solo: nil, duck: nil, cross: center)
        precondition(abs(gain - 0.8 * center) < 0.00001, "Crossfader multiplies each app's own volume")
        precondition(engine.gainValue(id: id, level: Level(level: 80, muted: true), solo: nil, duck: nil, cross: center) == 0)
        precondition(engine.gainValue(id: id, level: nil, solo: "other", duck: nil, cross: center) == 0)
        precondition(abs(engine.gainValue(id: id, level: nil, solo: nil, duck: 0.2, cross: center) - 0.2 * center) < 0.00001)
        precondition(engine.wantsTap(id: id, level: nil, solo: nil, route: nil, duck: nil, cross: center, filters: false),
                     "Equal-power attenuation needs an actual volume tap")
        precondition(engine.wantsTap(id: id, level: nil, solo: nil, route: nil, duck: nil, cross: 1, filters: true),
                     "EQ/filter keeps a volume tap at the full-volume crossfader endpoint")
        precondition(!engine.wantsTap(id: id, level: nil, solo: nil, route: nil, duck: nil, cross: 1, filters: false),
                     "Unity with neutral tone stays transparent")
        print("PASS: tap-engine gain composition and tone-only tap retention")
    }
}
