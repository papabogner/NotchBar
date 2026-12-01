# Notch DJ design

Short spec for v0.3. Code follows this document; change both together.

## Principles

- **Flat and native.** SF Pro and SF Mono, SF Symbols, system controls in windows. Vibrancy only where macOS uses it (Settings, Onboarding). No glass, no depth gradients, no 3D.
- **Teenage Engineering influence.** Monochrome with one accent, an 8 pt grid, small caps labels (10 pt, +0.6 tracking), mono numerals for every value.
- **Quiet when idle.** No meters, process taps or Bonjour browse while the panel is closed. Core Audio activity listeners may run so the closed notch can show live sources. Closed-notch bars use Core Animation only while audio is playing, and respect Reduce Motion and Low Power Mode.
- **Audio off the main thread.** The UI sends snapshots to the engine queue and reads atomics back. It never calls Core Audio tap APIs.

## Information architecture

```
Closed notch ──hover 0.25 s / click / ⌃⌥N──▶ Panel
             └── peeks (source / output / alert) expand height briefly
Panel
 ├─ HOME    now playing · master · now on this Mac · on the network
 ├─ MIXER   one strip per app · pinned alert volume · master strip
 └─ DJ      two decks + crossfader, laid out by the template
    Top bar    tabs left of the notch · template picker + settings right of it
Windows     Onboarding (first run, re-run from Settings) · Settings
Menu bar    icon: Automatic (Macs without a notch) / Always / Never
```

## Sizes

| Panel size | w × h (includes the notch strip) | Padding | Knob | Fader (MIXER) | Artwork |
|---|---|---|---|---|---|
| Compact | 720 × 380 | 16 | 44 | ≥ 172 | 120 |
| Regular (default) | 780 × 420 | 20 | 48 | ≥ 212 | 148 |
| Large | 820 × 460 | 20 | 54 | ≥ 252 | 170 |

- The panel is clamped to the screen width minus 32 pt and to 62 % of the screen height.
- No fader is shorter than 160 pt, and no knob is smaller than 44 pt. Buttons are at least 24 pt.
- The master knob is 96, 112 or 128 pt by panel size.
- HOME uses 80/80/96 pt artwork and 64/64/76 pt master knobs, 10 pt card padding and 8 pt gaps. Its content fits intrinsically; a hidden-indicator vertical scroll view is used only if the available height is too small.
- Closed notch profiles (Settings › Appearance):
  - **Classic:** attached to the camera housing (default with a hardware notch).
  - **Island:** floating capsule ~7 pt below the top edge; narrower idle width; springs into the expanded continuous panel. Default without a notch.
  - **Minimal Line:** 3 pt bar when idle; grows to an island when audio plays or on hover.
  - **Wide:** attached, spans further across the menu bar centre.
  - Live audio: artwork or app icon on the left, Core Animation bars (or a count) on the right. Optional mic/camera dots.
  - Peek: height grows by 36 pt under the pill for source / output / notice.
  - Colour: black / custom / accent / template / gradient, optional accent border and shadow. Content is light or dark from fill luminance.
  - Customizing style, colour, size or template expands the notch for a live preview (2 s idle collapse).

## Screens

- **HOME** has three columns plus a network strip.
  - **Now playing:** artwork, title, artist, source and transport. A scrubber appears when the player reports a timeline (Music, Spotify).
  - **Master:** a knob with a stereo meter, mute, and the output device menu.
  - **Now on this Mac:** playing, mic and recent sources, including the actively playing Music/Spotify source when Core Audio misses it (deduplicated by bundle ID). Clicking a row opens MIXER with that strip highlighted. Jump buttons for MIXER and DJ sit underneath.
  - **On the network:** compact horizontal chips, up to three devices (four in Large), Apple TV and playing devices first. Remaining devices appear in a `+N` menu. Apple TV can show pyatv now-playing; full details and setup hints remain in the tooltip.
  - The expanded rounded panel has an opaque backing independent of the closed pill's opacity setting and the content transition.
- **MIXER** shows strips for the playing apps, or every audio app when "Show silent apps" is on. The strips scroll horizontally, and the Systemtöne/alert-volume and master strips are pinned on the right.
  - Each strip has an icon, a name, a value, a fader with a meter, M (mute), S (solo) and an output menu.
  - Quick Look XPC helpers use the identity `com.apple.finder.quicklook`, the label "Quick Look (Finder)" and Finder's icon. Their real Core Audio process objects feed the existing taps. The activation-policy/Apple-app filters still apply to unrelated daemons.
  - Systemtöne controls macOS alert volume (0–100), independent of master output and process taps. Writes are serialized/coalesced and read back; previews never write or query it. Sound-server processes are represented by this pinned control, not tapped.
- **DJ** uses the template's layout. Every template has decks A and B, channel volume, CUE (solo) and a crossfader with SMOOTH, DIP and CUT curves.
  - Tone controls are HI, MID, LOW, FILTER and GAIN. Club leaves out GAIN.
  - Automatic decks use current players first, then the most recently playing apps. Explicit choices (including Empty) stay until Automatic is selected or the app exits. Choosing the other deck's app swaps the pair; both source menus also offer Swap Decks A/B.
  - Each deck uses matching per-app metadata/artwork. Music/Spotify transport is directly addressed; other running apps receive PID-scoped media keys through the existing Accessibility gate, requiring app support. Unsupported helper transport stays disabled. Missing metadata falls back to the real app's name/icon/status.
  - SMOOTH applies equal-power cos/sin multipliers through the existing per-app taps once the fader or deck selection is used. Individual app faders remain the base level; deck EQ stays live. Automatic discovery alone does not engage capture.
- **Banners** above the tab content show permission requests, a denied permission and errors.

## Interaction

- **Knob**
  - Drag vertically or horizontally; 200 pt covers the full range, and holding ⌥ gives ×0.2 precision.
  - The scroll wheel also adjusts it, with ⌥ for precision.
  - Double-click resets it.
  - Detents at the center and at the kill position, with an `.alignment` haptic.
  - A value bubble shows while dragging or scrolling.
  - VoiceOver can adjust it.
- **Fader**
  - Drags are relative, so a click never jumps the value. ⌥ gives precision, and the scroll wheel works.
  - Double-click sets 100 %.
  - Detent with a haptic at 100 %.
- **Crossfader:** the same as a fader, with a detent at the center. Double-click centers it.
- **Tabs:** click to switch. ⌃⌥M opens MIXER; pressing it again toggles between MIXER and DJ.
- **Close:** the pointer is away for 0.5 s, a click outside, ⌃⌥N, or a click on the notch strip.
- **Right-click** on the notch or the top bar: Settings, Onboarding, Quit.

## Motion

| What | Spec | With Reduce Motion |
|---|---|---|
| Open / close | `spring(response: 0.42, dampingFraction: 0.82)` on size and radii; content fades 0.18 s | 0.15 s ease-out, no spring |
| Hover grow | `spring(response: 0.3, dampingFraction: 0.7)` | none |
| Tab switch | indicator `matchedGeometryEffect`, `spring(0.35, 0.85)`; content slides 12 pt and fades | 0.12 s fade |
| Artwork HOME ↔ DJ | `matchedGeometryEffect` on the playing deck, same spring | none |
| Meters | 30 fps `TimelineView`, only while the panel is open; instant attack, 26 dB/s release, 1 s peak hold then 14 dB/s | unchanged (information) |
| Platter (Club) | 33⅓ rpm while that deck plays | static |
| Closed-notch bars | Core Animation `scale.y`, ~20 fps preferred range, only while audio plays | static bars |
| Peek | spring height + fade; auto-dismiss 2.5–10 s by kind; hover pauses when actions exist | fade only |

## Performance budget

- Closed + idle: event-driven Core Audio / CMIO listeners only. No timers.
- Closed + audio: CA bar animation; no SwiftUI TimelineView.
- Panel open: existing 30 fps meters when authorized; Bonjour browsers on; Apple TV poll 5 s if pyatv exists (plus one `atvremote scan` per open).
| Onboarding | notch grows into the wordmark, letters stagger 45 ms; steps fade and scale from 98 % | fade only |

Idle budget: no timers while the panel is closed. Meter-only taps are removed 2 s after the panel closes.

## Templates

All templates share `AppVolumeMixer`, `NowPlayingMonitor`, `MeterBank` and the controls. They differ in their tokens and their DJ layout.

| Template | Look | DJ layout |
|---|---|---|
| Studio | System accent, light and dark, filled cards, arc knobs, slim faders | Two deck cards with horizontal channel faders, crossfader below |
| K.O. | Off-white `#ECE9E2` or black, orange `#FF5A00`, 1 pt line art, SF Mono | TE grid: deck displays, 2 × 3 line-art knobs per deck, square CUE pads |
| Hardware Black | Matte `#0B0B0C`, white legends, amber LED ring knobs | DJM style: two channel columns with LED meters and vertical faders, master meter in the middle |
| Club | Near black, cyan and magenta decks | Two platters with level history, EQ in the middle, big crossfader |
| Minimal | Follows the system | Two restrained decks: artwork, transport, full tone, horizontal volume and crossfader |
| Classic | Original dark cyan/orange outlined cards | Twin decks, round dot/ring knobs, long vertical faders |
| Teenage | Original flat charcoal/orange channel grid | Two channel strips with stacked tone knobs and a Mac master section |

Classic and Teenage adapt `DJMixerView`, `TeenageMixerView` and `MixerChrome` from `2f21199^`, with the original NotchBar faces checked in `8225f55` and the live EQ integration in `49279c9`. They use current shared models/controls; the obsolete root/settings and permission paths are not reinstated.

**Tokens** (`ThemeTokens`) cover:

- Colors: `panel`, `header` and `headerText` (the band beside the notch), `surface`, `raised`, `line`, `text`, `secondary`, `tertiary`, `accent`, `onAccent`, `deckA`, `deckB`, and the meter colors (`meterLow`, `meterMid`, `meterHot`, `meterOff`).
- Radii and lines: `panelRadius`, `cardRadius`, `controlRadius`, `lineWidth`.
- Type: `textDesign`, the text roles `display`, `title`, `body`, `caption`, `label`, `value` and `bigValue` (set with `.djFont(_:)`), plus `labelTracking` and `uppercaseLabels`.
- Styles: `knob` (`.arc`, `.line`, `.ledRing`, `.solid`), `fader` (`.slim`, `.line`, `.hardware`, `.thick`), `meter` (`.bar`, `.segments`, `.led`) and `card` (`.filled`, `.outlined`, `.plain`).

**Adding a template:**

1. Add a case to `TemplateID` in `Theme/Templates.swift`, and return your template from `TemplateID.template`.
2. Write `struct MyTemplate: DJTemplate` next to the others. It provides `id`, `name`, `blurb`, `supportsLight`, `supportsDark`, `tokens(dark:)` and `@MainActor makeDJView()`.
3. Put the layout in `Panel/DJ/MyDJLayout.swift`. Build it from the shared pieces in `Panel/DJ/DeckSupport.swift`: `DeckControls` for the bindings, plus `ToneKnob`, `DeckFader`, `CueButton`, `DeckTitle`, `DeckArtwork`, `DeckWave`, `DeckCrossfader`, `CurvePicker` and `EmptyDeck`. Size everything from `\.panelMetrics`, so the layout works at all three panel sizes.
4. Run `python3 scripts/extract-strings.py --check`, then add the new name and blurb to `Resources/en.lproj` and `Resources/de.lproj`.

Controls read the tokens from the environment, so HOME, MIXER, the template picker previews and onboarding pick up the new style without further changes. Settings always uses the Studio tokens.

## Permissions

- **System Audio Recording (process taps)**
  - Read at launch with the TCC preflight, falling back to the last result Notch DJ saw.
  - Never requested at launch. It is requested only by the onboarding step or when a control that needs a tap is moved.
  - When denied, no tap is attempted. A banner links to Privacy & Security.
- **Automation (Music, Spotify):** macOS asks once, on the first track read.
- **Accessibility (optional):** only needed to send media keys to players that can't be scripted.
- `scripts/setup-signing.sh` gives local builds a stable signature, so these grants survive rebuilds.
