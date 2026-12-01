// Based on NotchBar (https://github.com/srisanthosh/NotchBar), GPLv3.
// Restores DJMixerView / MixerChrome from 2f21199^; the audio bindings use the current mixer.
import SwiftUI

/// The original cyan/orange two-deck face, with its round dot knobs and outlined cards.
struct ClassicDJLayout: View {
    @EnvironmentObject private var mixer: AppVolumeMixer

    var body: some View {
        VStack(spacing: 8) {
            HStack(spacing: 12) {
                ClassicDeck(deck: DeckControls(mixer: mixer, side: .a))
                ClassicDeck(deck: DeckControls(mixer: mixer, side: .b))
            }
            .frame(maxHeight: .infinity)
            DeckCrossfader(height: 26)
            CurvePicker(width: 56)
        }
    }
}

private struct ClassicDeck: View {
    let deck: DeckControls
    @Environment(\.djTokens) private var tokens
    @Environment(\.panelMetrics) private var metrics

    var body: some View {
        let tint = tokens.deck(deck.side)
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                DeckArtwork(deck: deck, size: 44, radius: 4)
                VStack(alignment: .leading, spacing: 4) {
                    DeckTitle(deck: deck, iconSize: nil)
                    DeckPlayback(deck: deck, compact: true)
                }
            }
            HStack(spacing: 0) {
                ForEach([ToneBand.hi, .mid, .low, .filter, .gain]) { band in
                    ClassicToneKnob(deck: deck, band: band, size: metrics.knob)
                        .frame(maxWidth: .infinity)
                }
            }
            .deckEnabled(deck.isLoaded)
            HStack(alignment: .center, spacing: 12) {
                if let meter = deck.meter {
                    MeterBar(source: meter, thickness: 5, stereo: true, look: .segments)
                        .frame(width: 12)
                }
                DeckFader(deck: deck, tint: tint, look: .hardware, showsMeter: false)
                    .frame(maxWidth: .infinity)
                    .deckEnabled(deck.isLoaded)
                VStack(spacing: 10) {
                    CueButton(deck: deck, width: 40)
                    Text(verbatim: deck.row?.muted == true ? "OFF" : "\(deck.row?.level ?? 0)")
                        .djFont(.value)
                        .foregroundStyle(tokens.text)
                }
            }
            .frame(maxHeight: .infinity)
        }
        .padding(10)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(tint.opacity(0.45), lineWidth: 1))
    }
}

/// The full ring and dot from MixerChrome's FlatKnob, retaining current detents and input handling.
struct ClassicToneKnob: View {
    let deck: DeckControls
    let band: ToneBand
    let size: CGFloat
    @Environment(\.djTokens) private var tokens
    @State private var tracker = DetentTracker(detents: [])
    @State private var active = false

    private var value: Double { deck.tone(band).wrappedValue }
    private var tint: Color {
        switch band {
        case .hi: return tokens.text
        case .mid: return tokens.secondary
        case .low: return tokens.text
        case .filter, .gain: return tokens.deck(deck.side)
        }
    }

    var body: some View {
        VStack(spacing: 5) {
            ZStack {
                Circle().fill(band == .low ? Color.black : Color.clear)
                Circle().strokeBorder(band == .low ? tokens.text : tokens.raised, lineWidth: 2)
                Circle().trim(from: 0, to: value)
                    .stroke(tint, style: StrokeStyle(lineWidth: 2, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .padding(1)
                Circle().fill(tokens.text)
                    .frame(width: 4, height: 4)
                    .offset(y: -size * 0.32)
                    .rotationEffect(.degrees(-140 + value * 280))
            }
            .frame(width: size, height: size)
            .overlay {
                InputSurface(axis: .both, onBegin: begin,
                             onDrag: { delta, precise in move(delta, precise: precise, divisor: 200) },
                             onEnd: { tracker.end(); active = false },
                             onDoubleClick: { deck.tone(band).wrappedValue = 0.5 },
                             onScroll: { delta, precise in move(delta, precise: precise, divisor: 400) })
            }
            .overlay(alignment: .top) {
                if active { ValueBubble(text: ToneText.value(band, value)).offset(y: -24) }
            }
            Text(verbatim: band.label).djFont(.label).foregroundStyle(tokens.secondary)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("Deck \(deck.side.letter) \(band.label)"))
        .accessibilityValue(ToneText.value(band, value))
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: deck.tone(band).wrappedValue = min(1, value + 0.05)
            case .decrement: deck.tone(band).wrappedValue = max(0, value - 0.05)
            @unknown default: break
            }
        }
    }

    private func begin() {
        active = true
        tracker.detents = band.isEQ ? [0, 0.5] : [0.5]
        tracker.begin(at: value)
    }

    private func move(_ delta: CGSize, precise: Bool, divisor: Double) {
        tracker.detents = band.isEQ ? [0, 0.5] : [0.5]
        let (next, entered) = tracker.move(from: value, by: Double(delta.width + delta.height) / divisor * (precise ? 0.2 : 1))
        if entered { Detent.tick() }
        deck.tone(band).wrappedValue = next
    }
}
