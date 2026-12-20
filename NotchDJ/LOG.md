# NotchDJ work log

## 2026-11-29 — Philipp (verbatim)

In NotchDJ (SwiftUI notch panel app, Swift 6, macOS 14), fix the START/HOME layout based on user feedback from a screenshot:
1. The panel content is too tall: the "IM NETZWERK" (network devices, incl. Apple TV) card is cut off at the bottom and nothing scrolls. Make the HOME/START view COMPACT so that everything (now playing, master, active apps, network/Apple TV card) fits at a glance WITHOUT scrolling, on the Medium and Large panel sizes and on a MacBook screen (~800pt high). Reduce paddings, artwork size, knob size; make network card a compact horizontal strip/list showing max ~3-4 devices with Apple TV and playing devices first (rest as "+N"). Also make the content scroll as a safety net only if it still overflows (ScrollView with hidden indicators, only active when needed).
2. Panel background must be fully opaque (or at least very high opacity dark) - currently windows behind show through on the right side. Keep the Dynamic-Island/pill style looks.
3. "AKTIVE APPS" stays empty even though music (Music/Spotify) plays. Make the active apps list also include the now-playing app (from NowPlayingMonitor bundle id/app name) as a fallback when the audio tap activity doesn't list it.
Keep changes minimal and additive; don't touch the sound permission / signing logic. Rebuild with `cd NotchDJ && ./build.sh` until it prints "Built". Commit "Notch DJ: compact HOME layout, opaque panel, active apps fallback (Codex)". Do not push.

## 2026-11-29 — Codex outcome

- Implemented compact HOME-only artwork/knob sizes, tighter card/outer padding, and a compact network strip. Three devices (four in Large), Apple TVs and playing devices prioritized, remainder in a +N menu. Full device details/setup hints remain in tooltips.
- `ViewThatFits` uses the intrinsic non-scrolling layout first, then a hidden-indicator vertical ScrollView only on overflow; no nested active-app scroller.
- Added full opaque backing inside the existing rounded panel clip, independent of expanded-content transitions.
- ActivityCenter merges the actively playing NowPlayingMonitor source by bundle ID and refreshes on now-playing changes. Audio permissions, tap engine, signing and build script unchanged.
- Release build completed with `Built build/Notch DJ.app (signed with "Notch DJ Local Signing")`; codesign verification passed. The initial sandboxed build failed at SwiftPM's nested sandbox; rerunning the unchanged command outside that sandbox succeeded. Existing AppVolumeMixer.swift availability warning remains unrelated.
- Native NSHostingView renders of the production panel at a simulated 1280 × 800 pt screen: Compact 720 × 380, Regular 780 × 420, Large 820 × 460; normal and two-line-title cases all have zero NSScrollViews. Regular/Large screenshots inspected; every card and network strip visible, labels fit. Fixture devices/track are preview-only, not live-device evidence.
- Safety-scroll check: a 728 × 150 viewport exposes a 297 pt document and scrolls to y=120. Opacity sampling passes for Regular/Large interiors (alpha 1) and outside corners (alpha 0).
- Swift 6 ActivityCenter harness passes missing tap source, deduplication, independent now-playing updates, pause/nil cleanup, and preservation of microphone/recent sources.
- `python3 scripts/extract-strings.py --check`: 256 keys, all present. `git diff --check`: passed.
- Local QA artifacts (ignored): `build/home-qa/` (render harness, PNGs, layout-checks-en.txt, OpacityQA.swift). Extra bundled German preview invocation aborted without output; German runtime rendering is not claimed. Localized source-key check passed.
- Commit title: `Notch DJ: compact HOME layout, opaque panel, active apps fallback (Codex)`. No push or deployment.

## 2026-12-01 — Philipp: restore DJ layouts, complete decks, helper/system audio

> NotchDJ (Swift 6, SwiftUI, macOS 14, in ./NotchDJ). Three tasks, keep changes additive, don't touch signing/permission logic:
>
> 1. RESTORE OLD DJ VIEWS: the user loved the DJ views from older versions. They were deleted in commit 2f21199: NotchDJ/Sources/NotchDJ/Mixer/DJMixerView.swift, TeenageMixerView.swift, MixerChrome.swift, MixerPanel.swift, Notch/DJRootView.swift, Shared/DJChrome.swift, App/DJSettings.swift (see `git show 2f21199^:<path>`). Also look at the original NotchBar app commits 8225f55 and 49279c9 ("MIXER and DJ faces", "deck EQ live") for the DJ faces. Bring those looks back as additional selectable DJ templates/layouts (e.g. "Classic" and "Teenage") inside the current Panel/DJ layout system and theme/template picker, adapted to the current models (DJModel, AppVolumeMixer, DeckTone). Keep the existing 5 templates.
>
> 2. FINISH DJ MODE for all layouts: automatically assign the two currently playing (or most recently playing) apps to Deck A and Deck B (user can swap/choose via menu); the crossfader really crossfades the volumes of the two deck apps (equal-power curve) via the existing per-app volume taps; each deck shows app icon, title, artist, artwork if available (NowPlaying for the matching app) and has play/pause; per-deck EQ/filter stays live.
>
> 3. QUICK LOOK / SYSTEM SOUNDS in the mixer: when the user plays a movie in Finder Quick Look (space bar), the audio comes from a helper process (e.g. QuickLookUIService / com.apple.quicklook.*), and alert sounds from the system sound server. Make sure such helper processes are NOT filtered out of the mixer: map them to a friendly row "Quick Look (Finder)" with the Finder icon, and add a pinned "Systemtöne" row that controls the alert volume (e.g. via `osascript -e "set volume alert volume N"` or the proper API). Check how AudioActivityMonitor / AppVolumeMixer build the list and why helper processes without a regular app bundle are dropped.
>
> Rebuild with `cd NotchDJ && ./build.sh` until it prints "Built". Commit "Notch DJ: restore classic DJ views, finish decks, Quick Look + system sounds (Codex)". Do not push.

## 2026-12-01 — Codex result: Classic/Teenage, complete decks, helper/system audio

Implemented locally:
- Added Classic and Teenage templates from the deleted `2f21199^` DJ/Teenage/MixerChrome sources, checked against original `8225f55` and `49279c9`; all five existing template IDs remain. Existing template pickers enumerate all seven automatically. Minimal now supports both decks and tone/crossfade. All layouts show matching player metadata/artwork and transport.
- Added current/recent automatic deck selection, retained paused running apps, explicit choices/Empty, source-exit fallback, Swap A/B and Automatic menus. Existing per-app tap path applies equal-power gains (101 positions checked), 30 Hz control coalescing and live deck EQ/filter mapping.
- NowPlaying keeps separate Music/Spotify snapshots and covers. Transport directly addresses those players; other regular apps receive PID-scoped media keys through the unchanged Accessibility guard. App support is required; unsupported Quick Look helper transport stays disabled rather than targeting another deck.
- Quick Look XPC/helper identities map before regular-app/Apple-media filtering to `Quick Look (Finder)` with Finder icon, retaining process object IDs. Pinned Systemtöne controls the real macOS alert volume using bounded Standard Additions commands, serialized/coalesced writes, readback and retry. Preview objects never change sound settings.

Validation:
- `cd NotchDJ && ./build.sh`: `Built build/Notch DJ.app (signed with "Notch DJ Local Signing")`. Existing unrelated availability warning remains. `codesign --verify --deep --strict` passed. Build/signing scripts, entitlements, Info.plist and PermissionCenter unchanged; mixer capture/permission functions unchanged.
- `python3 NotchDJ/scripts/check-decks.py`: native Swift 6 production-source regression harness passed current/recent/paused apps, explicit choices/Empty, swaps, exits, helper IDs, automatic assignment after crossfade, 101 equal-power positions, engine gain composition and tone-only tap retention/mapping.
- `python3 NotchDJ/scripts/check-dj.py`: isolated preview metadata/cover/transport checks passed; native NSHostingView renders produced for all seven templates × all three sizes. Compact layouts, restored Regular/Large views, empty decks and pinned mixer controls visually inspected. Corrected compressed Hardware knob labels, narrow K.O. metadata and wrapped Club status. Artifacts: `build/dj-qa/`. Render fixtures are not live playback evidence; app icon discovery in the sandbox preview uses its fallback.
- `scripts/test-system-sounds.swift`, compiled against AudioActivityMonitor/SystemSounds: helper classification, bounded alert scripts and preview isolation passed; real alert-volume read returned 100. No real system-volume write or Quick Look movie playback was performed.
- `python3 NotchDJ/scripts/extract-strings.py --check`: 269 keys complete in German/English. `git diff --check` passed.

Live listening, hardware output, Quick Look movie capture and generic-app media-key compatibility are not claimed as tested. No push. Intended local commit: `Notch DJ: restore classic DJ views, finish decks, Quick Look + system sounds (Codex)`.

Kopf anpassen (previous owner Codex HOME-fix task is not active): the HOME-fix state remains valid; this DJ/helper extension is implemented and tested as above, with live audio acceptance distinguished from the native preview/regression checks.
