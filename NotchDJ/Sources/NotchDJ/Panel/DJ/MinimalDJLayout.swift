import SwiftUI

/// Quiet two-deck layout: artwork, transport, tone and channel volume without extra chrome.
struct MinimalDJLayout: View {
    @EnvironmentObject private var mixer: AppVolumeMixer

    var body: some View {
        VStack(spacing: 14) {
            HStack(spacing: 24) {
                MinimalDeck(deck: DeckControls(mixer: mixer, side: .a))
                MinimalDeck(deck: DeckControls(mixer: mixer, side: .b))
            }
            .frame(maxHeight: .infinity)
            HStack(spacing: 16) {
                DeckCrossfader(height: 32)
                CurvePicker(width: 48)
            }
        }
        .padding(.horizontal, 4)
    }
}

private struct MinimalDeck: View {
    let deck: DeckControls
    @Environment(\.djTokens) private var tokens
    @Environment(\.panelMetrics) private var metrics

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                DeckArtwork(deck: deck, size: metrics.size == .large ? 80 : 64)
                VStack(alignment: .leading, spacing: 6) {
                    DeckTitle(deck: deck, iconSize: nil)
                    DeckPlayback(deck: deck, compact: true)
                }
            }
            DeckWave(deck: deck)
                .frame(minHeight: 20, maxHeight: .infinity)
            HStack(spacing: 0) {
                ForEach(ToneBand.allCases) { band in
                    ToneKnob(deck: deck, band: band, size: 44)
                        .frame(maxWidth: .infinity)
                }
            }
            .deckEnabled(deck.isLoaded)
            HStack(spacing: 10) {
                CueButton(deck: deck, width: 40)
                DeckFader(deck: deck, axis: .horizontal)
                    .frame(height: 30)
                    .deckEnabled(deck.isLoaded)
                Text(verbatim: "\(deck.row?.level ?? 0)")
                    .djFont(.value)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }
}
