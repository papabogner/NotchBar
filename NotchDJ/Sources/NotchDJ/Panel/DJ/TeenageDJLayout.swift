// Based on NotchBar (https://github.com/srisanthosh/NotchBar), GPLv3.
// Restores TeenageMixerView's flat channel grid and Mac master section from 2f21199^.
import SwiftUI

struct TeenageDJLayout: View {
    @EnvironmentObject private var mixer: AppVolumeMixer
    var body: some View {
        VStack(spacing: 10) {
            HStack(alignment: .top, spacing: 20) {
                TeenageChannel(deck: DeckControls(mixer: mixer, side: .a))
                TeenageChannel(deck: DeckControls(mixer: mixer, side: .b))
                TeenageMaster()
            }
            .frame(maxHeight: .infinity)
            DeckCrossfader(height: 26)
            CurvePicker(width: 56)
        }
    }
}

private struct TeenageChannel: View {
    let deck: DeckControls
    @EnvironmentObject private var mixer: AppVolumeMixer
    @Environment(\.djTokens) private var tokens

    var body: some View {
        VStack(spacing: 8) {
            HStack(spacing: 8) {
                DeckArtwork(deck: deck, size: 38, radius: 4)
                VStack(alignment: .leading, spacing: 4) {
                    DeckTitle(deck: deck, iconSize: nil)
                    DeckPlayback(deck: deck, compact: true)
                }
            }
            HStack(alignment: .top, spacing: 14) {
                VStack(spacing: 6) {
                    Text(verbatim: deck.row?.muted == true ? "OFF" : "\(deck.row?.level ?? 0)")
                        .djFont(.value)
                    HStack(spacing: 6) {
                        if let meter = deck.meter {
                            MeterBar(source: meter, thickness: 5, look: .segments)
                        }
                        DeckFader(deck: deck, tint: tokens.accent, look: .hardware, showsMeter: false)
                            .frame(width: 36)
                    }
                    .frame(maxHeight: .infinity)
                    HStack(spacing: 6) {
                        PadButton(title: "M", active: deck.row?.muted == true, tint: tokens.accent,
                                  width: 26, height: 24, help: String(localized: "Mute")) {
                            if let id = deck.appID { mixer.toggleMute(id) }
                        }
                        PadButton(title: "S", active: deck.cueOn, tint: tokens.accent,
                                  width: 26, height: 24, help: String(localized: "Solo")) {
                            deck.toggleCue()
                        }
                    }
                }
                .frame(width: 60)
                VStack(spacing: 6) {
                    HStack(spacing: 12) {
                        ClassicToneKnob(deck: deck, band: .hi, size: 44)
                        ClassicToneKnob(deck: deck, band: .mid, size: 44)
                    }
                    HStack(spacing: 12) {
                        ClassicToneKnob(deck: deck, band: .low, size: 44)
                        ClassicToneKnob(deck: deck, band: .filter, size: 44)
                    }
                    ClassicToneKnob(deck: deck, band: .gain, size: 44)
                }
            }
            .deckEnabled(deck.isLoaded)
            .frame(maxHeight: .infinity)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }
}

private struct TeenageMaster: View {
    @EnvironmentObject private var mixer: AppVolumeMixer
    @Environment(\.djTokens) private var tokens

    var body: some View {
        VStack(spacing: 12) {
            SectionLabel("Mac")
            DJKnob(value: Binding(get: { Double(mixer.master.level) / 100 },
                                  set: { mixer.setMasterLevel(Int(($0 * 100).rounded())) }),
                   label: String(localized: "Master"), size: 64, bipolar: false, tint: tokens.accent)
            Text(verbatim: mixer.master.muted ? "OFF" : "\(mixer.master.level)")
                .djFont(.value)
            MeterBar(source: MeterSource(bank: mixer.meters, id: nil), axis: .horizontal,
                     thickness: 5, stereo: true, look: .segments)
            PadButton(title: "M", active: mixer.master.muted, tint: tokens.accent,
                      width: 26, height: 24, help: String(localized: "Mute")) {
                mixer.toggleMasterMute()
            }
            SystemOutputMenu(compact: true)
            Spacer(minLength: 0)
        }
        .frame(width: 96)
        .padding(.top, 4)
    }
}
